defmodule Orbital.ManeuverDesign.StationKeeping do
  @moduledoc """
  Simulates predictive impulsive station keeping with a compiled propulsion system.
  A policy module prepares its configuration, forecasts its next action on a dense
  coast and builds a bounded targeting problem. All times are seconds.
  """
  alias Orbital.Astro.Propagators.Numerical.DOP853
  alias Orbital.ManeuverDesign, as: MD
  alias MD.{Problem, Plan}
  alias MD.StationKeeping.{Arc, Excursions}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Arguments, Vector3}
  alias Orbital.Propulsion

  def run(%Problem{} = base, system, mode, {module, options}, opts \\ []) do
    with :ok <- validate_options(opts),
         {DOP853, _} <- base.integrator,
         {:ok, engine} <- Propulsion.operating_point(system, mode),
         {:ok, policy} <- module.prepare(options, base),
         {:ok, config} <- settings(base, system, engine, policy, opts),
         {:ok, anchor} <-
           Numerical.propagate_at(base.scenario, base.forces, base.integrator, [0.0]),
         forces = Enum.zip(Enum.map(base.forces, &elem(&1, 0)), anchor.assumptions.forces),
         provenance = %{
           scenario_id: base.scenario.id,
           policy_options: policy_identity(options),
           control: Map.drop(config, [:engine]),
           forces: forces,
           integrator: base.integrator,
           system_digest: engine.system_digest
         },
         binding =
           fingerprint({base.scenario, provenance, module, policy_identity(options), config}),
         config =
           Map.merge(config, %{provenance: provenance, base: base, module: module, policy: policy}),
         {:ok, checkpoint} <- checkpoint(Keyword.get(opts, :checkpoint), binding, base, config) do
      loop(config, checkpoint, Keyword.get(opts, :cycles, :infinity), %{
        propagation_us: 0,
        targeting_us: 0,
        observation_us: 0,
        evaluations: 0,
        forecast_s: 0.0,
        skipped_solves: 0
      })
    else
      :error -> {:error, :unknown_mode}
      {:error, _} = error -> error
      _ -> {:error, :dense_ephemeris_required}
    end
  catch
    {:arc_error, r} -> {:error, r}
  end

  defp validate_options(opts) do
    valid =
      Keyword.keyword?(opts) and
        Keyword.keys(opts) --
          [
            :cycles,
            :checkpoint,
            :lead_s,
            :settling_s,
            :min_spacing_s,
            :min_delta_v_km_s,
            :chunk_s,
            :subdivisions,
            :max_burns
          ] == []

    if valid, do: :ok, else: {:error, :invalid_station_keeping_options}
  end

  defp settings(base, system, point, policy, opts) do
    sc = base.scenario.spacecraft
    wet = sc.dry_mass_kg + sc.propellant_mass_kg

    config = %{
      mu: base.mu,
      horizon: base.scenario.duration_s,
      engine:
        Map.take(point, [:thrust_n, :isp_s, :mass_flow_kg_s, :axis_body, :system_digest, :mode]),
      floor: system.floor_kg,
      lead_s: Keyword.get(opts, :lead_s, policy.period),
      settling_s: Keyword.get(opts, :settling_s, policy.period),
      spacing_s: Keyword.get(opts, :min_spacing_s, 0),
      min_dv: Keyword.get(opts, :min_delta_v_km_s, 0),
      chunk:
        Keyword.get(
          opts,
          :chunk_s,
          2 * Map.get(policy, :cycle, 8 * policy.period) + 3 * policy.period
        ),
      samples: Keyword.get(opts, :subdivisions, 32),
      max_burns: Keyword.get(opts, :max_burns, 10000)
    }

    cycles = Keyword.get(opts, :cycles, :infinity)

    if (cycles == :infinity or (is_integer(cycles) and cycles >= 0)) and
         Enum.all?(
           [
             config.chunk,
             config.lead_s,
             config.spacing_s,
             config.settling_s,
             config.min_dv,
             config.horizon
           ],
           &Arguments.finite_number?/1
         ) and config.horizon > 0 and
         base.scenario.maneuvers == [] and wet >= system.floor_kg and
         wet <= system.floor_kg + system.usable_kg + 1.0e-9 and
         config.chunk >= 2 * policy.period and config.lead_s >= 0 and
         config.chunk > config.lead_s + policy.period and
         config.spacing_s >= 0 and config.settling_s >= 0 and config.min_dv >= 0 and
         is_integer(config.samples) and config.samples in 4..1024 and is_integer(config.max_burns) and
         config.max_burns >= 0 do
      {:ok, config}
    else
      {:error, :invalid_station_keeping_configuration}
    end
  end

  defp checkpoint(nil, binding, b, config) do
    sc = b.scenario.spacecraft

    {:ok,
     %{
       binding: binding,
       state: b.scenario.initial_state,
       mass: sc.dry_mass_kg + sc.propellant_mass_kg,
       origin: Orbital.Foundation.Epoch.to_seconds(b.scenario.initial_state.epoch),
       index: 0,
       remaining: config.horizon,
       measurement_us: 0,
       segments: [],
       rows: [],
       burns: [],
       last_burn: nil,
       last_actions: %{},
       count: 0
     }}
  end

  defp checkpoint(%{binding: binding, checkpoint_digest: expected} = record, binding, _, _) do
    data = Map.delete(record, :checkpoint_digest)

    if fingerprint(data) == expected,
      do: {:ok, Map.put(data, :measurement_us, 0)},
      else: {:error, :checkpoint_mismatch}
  end

  defp checkpoint(_, _, _, _), do: {:error, :checkpoint_mismatch}

  defp loop(config, checkpoint, left, metrics) do
    cond do
      checkpoint.remaining <= 1.0e-7 ->
        finish(checkpoint, config, "horizon_reached", metrics)

      left == 0 ->
        {:paused, seal(checkpoint),
         %{metrics | observation_us: metrics.observation_us + checkpoint.measurement_us}}

      true ->
        base = rebase(config.base, checkpoint.state, checkpoint.mass, config.floor)

        lookahead =
          if function_exported?(config.module, :lookahead, 2),
            do: config.module.lookahead(config.policy, checkpoint),
            else: config.chunk

        span =
          min(
            checkpoint.remaining,
            min(config.chunk, max(lookahead, config.policy.period + config.lead_s + 1))
          )

        {us, result} = :timer.tc(fn -> Arc.coast(base, span) end)

        with {:ok, arc} <- result do
          {obs, decision} =
            :timer.tc(fn ->
              config.module.forecast(
                arc,
                config.policy,
                Map.put(config, :last_actions, checkpoint.last_actions)
              )
            end)

          metrics = %{
            metrics
            | forecast_s: metrics.forecast_s + span,
              propagation_us: metrics.propagation_us + us,
              observation_us: metrics.observation_us + obs
          }

          next = if left == :infinity, do: left, else: left - 1

          case decision do
            {:terminate, reason, detail} ->
              finish(checkpoint, config, reason, metrics, detail)

            {:coast, values} ->
              advance =
                if span == checkpoint.remaining,
                  do: span,
                  else: span - config.policy.period - config.lead_s

              checkpoint = measure(checkpoint, config, arc, advance)
              checkpoint = advance(checkpoint, arc, advance, values, "coast", checkpoint.mass)
              loop(config, checkpoint, next, metrics)

            {:skip, axis, due, advance, values} ->
              checkpoint = %{
                checkpoint
                | last_actions: Map.put(checkpoint.last_actions, axis, arc.origin + due)
              }

              checkpoint =
                measure(checkpoint, config, arc, due)
                |> measure(config, arc, advance, due)

              checkpoint = advance(checkpoint, arc, advance, values, "coast", checkpoint.mass)
              loop(config, checkpoint, next, metrics)

            {:burn, t, values} ->
              earliest =
                if checkpoint.last_burn,
                  do:
                    max(
                      checkpoint.last_burn + max(config.spacing_s, config.settling_s) - arc.origin,
                      0
                    ),
                  else: 0

              cond do
                max(t, earliest) >= span ->
                  checkpoint =
                    measure(checkpoint, config, arc, span)
                    |> advance(arc, span, values, "coast", checkpoint.mass)

                  if checkpoint.remaining <= 1.0e-7,
                    do: finish(checkpoint, config, "horizon_reached_pending_burn", metrics),
                    else: loop(config, checkpoint, next, metrics)

                earliest > t + 1.0e-7 ->
                  checkpoint =
                    measure(checkpoint, config, arc, earliest)
                    |> advance(arc, earliest, values, "settling", checkpoint.mass)

                  loop(config, checkpoint, next, metrics)

                true ->
                  target(config, checkpoint, next, metrics, arc, t, values)
              end
          end
        end
    end
  end

  defp target(config, checkpoint, next, metrics, arc, t, values) do
    base = rebase(config.base, Arc.state(arc, t), checkpoint.mass, config.floor)
    id = "cycle-#{checkpoint.index + 1}"

    {setup, result} =
      :timer.tc(fn -> config.module.design(base, config.policy, config, id, values) end)

    metrics = %{metrics | targeting_us: metrics.targeting_us + setup}

    with {:ok, problem, duration, axis} <- result do
      cond do
        Enum.any?(
          problem.scenario.maneuvers,
          &(Orbital.Foundation.Epoch.diff(&1.epoch, checkpoint.state.epoch) > checkpoint.remaining)
        ) ->
          pending(config, checkpoint, metrics, arc, t, values)

        Enum.sum_by(problem.scenario.maneuvers, &Vector3.norm(&1.delta_v_km_s)) < config.min_dv ->
          dt =
            min(
              arc.duration,
              max(
                t + config.policy.period,
                Map.get(values, "predicted_crossing_epoch_s", arc.origin + t) - arc.origin +
                  config.policy.period
              )
            )

          checkpoint =
            measure(checkpoint, config, arc, dt)
            |> advance(arc, dt, values, "deadband", checkpoint.mass)

          loop(config, checkpoint, next, %{metrics | skipped_solves: metrics.skipped_solves + 1})

        checkpoint.count + length(problem.scenario.maneuvers) > config.max_burns ->
          finish(checkpoint, config, "max_burns", metrics)

        true ->
          {us, result} = :timer.tc(fn -> MD.solve(problem) end)
          metrics = %{metrics | targeting_us: metrics.targeting_us + us}

          case result do
            {:ok, sol} ->
              metrics = %{metrics | evaluations: metrics.evaluations + sol.metrics.evaluations}

              commit(
                config,
                checkpoint,
                next,
                metrics,
                arc,
                t,
                values,
                problem,
                duration,
                axis,
                sol
              )

            {:error, %{reason: :propellant_exhausted}} ->
              finish(checkpoint, config, "propellant_floor", metrics)

            {:error, failure} ->
              finish(checkpoint, config, "targeting_failed", metrics, %{
                "cycle" => checkpoint.index + 1,
                "reason" => json(failure.reason),
                "history" => json(failure.history)
              })
          end
      end
    end
  end

  defp commit(config, checkpoint, next, metrics, arc, t, values, problem, duration, axis, sol) do
    rows = sol.plan["burns"]
    last = List.last(rows)
    times = Enum.map(sol.burns, &Orbital.Foundation.Epoch.to_seconds(&1.epoch))

    spaced =
      Enum.all?(Enum.chunk_every(sol.burns, 2, 1, :discard), fn [a, b] ->
        Orbital.Foundation.Epoch.diff(b.epoch, a.epoch) >= config.spacing_s
      end)

    horizon = arc.origin + checkpoint.remaining
    duration = min(duration, checkpoint.remaining - t)

    cond do
      List.last(times) > horizon ->
        pending(config, checkpoint, metrics, arc, t, values)

      last["mass_after_kg"] < config.floor ->
        finish(checkpoint, config, "propellant_floor", metrics)

      not spaced ->
        finish(checkpoint, config, "infeasible_burn_spacing", metrics)

      sol.plan["total_delta_v_km_s"] < config.min_dv ->
        dt = min(arc.duration, max(t, config.policy.period))
        checkpoint = measure(checkpoint, config, arc, dt)

        loop(
          config,
          advance(checkpoint, arc, dt, values, "deadband", checkpoint.mass),
          next,
          metrics
        )

      true ->
        {us, result} = :timer.tc(fn -> Arc.coast(problem, duration, sol.burns) end)

        with {:ok, accepted} <- result do
          checkpoint =
            measure(checkpoint, config, arc, t)
            |> measure(config, accepted, duration)

          values =
            Map.merge(values, %{
              "axis" => to_string(axis),
              "iterations" => length(sol.history) - 1,
              "goals" => sol.plan["goals"],
              "delta_v_km_s" => sol.plan["total_delta_v_km_s"]
            })

          checkpoint = %{
            checkpoint
            | burns: Enum.reverse(rows, checkpoint.burns),
              remaining: checkpoint.remaining - t,
              count: checkpoint.count + length(rows),
              last_actions:
                Map.put(
                  checkpoint.last_actions,
                  axis,
                  Map.get(values, "control_epoch_s", hd(times))
                ),
              last_burn: List.last(times)
          }

          checkpoint =
            advance(checkpoint, accepted, duration, values, "burn", last["mass_after_kg"])

          loop(config, checkpoint, next, %{metrics | propagation_us: metrics.propagation_us + us})
        end
    end
  end

  defp pending(config, checkpoint, metrics, arc, t, values) do
    base = rebase(config.base, Arc.state(arc, t), checkpoint.mass, config.floor)
    dt = checkpoint.remaining - t
    {us, result} = :timer.tc(fn -> Arc.coast(base, dt) end)

    with {:ok, tail} <- result do
      checkpoint = measure(checkpoint, config, arc, t) |> measure(config, tail, dt)

      checkpoint =
        advance(%{checkpoint | remaining: dt}, tail, dt, values, "pending_burn", checkpoint.mass)

      finish(checkpoint, config, "horizon_reached_pending_burn", %{
        metrics
        | propagation_us: metrics.propagation_us + us
      })
    end
  end

  defp measure(checkpoint, config, arc, dt, from \\ 0.0)
  defp measure(checkpoint, _, _, dt, from) when dt <= from, do: checkpoint

  defp measure(checkpoint, config, arc, dt, from) do
    {us, observations} =
      :timer.tc(fn ->
        Excursions.measure(
          arc,
          dt,
          config.policy.period / 32,
          config.module.quantities(config.policy),
          from
        )
      end)

    segment = %{
      "start_epoch_s" => arc.origin + from,
      "end_epoch_s" => arc.origin + dt,
      "observations" => observations
    }

    segment =
      if function_exported?(config.module, :events, 3) do
        events = config.module.events(arc, dt, config.policy)

        events =
          if from == 0,
            do: events,
            else: Enum.filter(events, &(&1["epoch_s"] >= arc.origin + from))

        Map.put(segment, "events", events)
      else
        segment
      end

    %{
      checkpoint
      | measurement_us: checkpoint.measurement_us + us,
        segments: [segment | checkpoint.segments]
    }
  end

  defp advance(checkpoint, arc, duration, values, action, mass) do
    s = Arc.state(arc, duration)

    row =
      Map.merge(values, %{
        "epoch_s" => Orbital.Foundation.Epoch.to_seconds(s.epoch),
        "decision" => action,
        "position_km" => Tuple.to_list(s.position_km),
        "velocity_km_s" => Tuple.to_list(s.velocity_km_s),
        "mass_kg" => mass
      })

    %{
      checkpoint
      | state: s,
        mass: mass,
        remaining: checkpoint.remaining - duration,
        index: checkpoint.index + 1,
        rows: [row | checkpoint.rows]
    }
  end

  defp rebase(base, state, mass, floor) do
    s = base.scenario
    sc = %{s.spacecraft | dry_mass_kg: floor, propellant_mass_kg: mass - floor}
    %{base | scenario: %{s | initial_state: state, spacecraft: sc, maneuvers: []}}
  end

  defp finish(checkpoint, config, status, metrics, detail \\ nil) do
    metrics = %{metrics | observation_us: metrics.observation_us + checkpoint.measurement_us}
    rows = Enum.reverse(checkpoint.rows)
    burns = Enum.reverse(checkpoint.burns)

    axes =
      Enum.reduce(rows, %{}, fn row, acc ->
        if row["axis"],
          do: Map.update(acc, row["axis"], row["delta_v_km_s"], &(&1 + row["delta_v_km_s"])),
          else: acc
      end)

    segments = Enum.reverse(checkpoint.segments)
    rows = east_west_peaks(rows, segments)
    elapsed = config.horizon - checkpoint.remaining
    annual = Map.new(axes, fn {k, v} -> {k, v * 1000 * 31_557_600 / elapsed} end)

    plan = %{
      "schema_contract" => "station_keeping_plan.v1",
      "problem_fingerprint" => checkpoint.binding,
      "policy" => inspect(config.module),
      "provenance" => json(config.provenance),
      "engine" => Map.new(config.engine, fn {k, v} -> {to_string(k), v} end),
      "termination" => status,
      "cycles" => rows,
      "segments" => segments,
      "excursions" => Excursions.combine(segments),
      "burns" => burns,
      "elapsed_s" => elapsed,
      "total_delta_v_km_s" => Enum.sum_by(burns, & &1["delta_v_magnitude_km_s"]),
      "propellant_used_kg" => Enum.sum_by(burns, & &1["propellant_used_kg"]),
      "delta_v_km_s_by_axis" => axes,
      "delta_v_m_s_per_year_by_axis" => annual
    }

    plan = if detail, do: Map.put(plan, "failure", detail), else: plan

    with {:ok, scheduled} <- Plan.replay(plan, checkpoint.state.frame),
         do:
           {:ok,
            %{
              plan: plan,
              burns: scheduled,
              checkpoint: seal(checkpoint),
              metrics: metrics
            }}
  end

  defp east_west_peaks(rows, segments) do
    cycles =
      for row <- rows,
          (row["axis"] || row["opportunity"]) == "east_west",
          is_number(row["control_epoch_s"]),
          do: row["control_epoch_s"]

    ends = tl(cycles ++ [:horizon])

    {peaks, _} =
      Enum.map_reduce(Enum.zip(cycles, ends), segments, fn {start, stop}, remaining ->
        remaining = Enum.drop_while(remaining, &(&1["end_epoch_s"] <= start + 1.0e-6))

        {interval, tail} =
          Enum.split_while(remaining, &(stop == :horizon or &1["start_epoch_s"] < stop - 1.0e-6))

        peak =
          Enum.reduce(interval, 0.0, fn segment, peak ->
            obs = segment["observations"]["longitude_error_rad"]
            max(peak, max(abs(obs["minimum"]), abs(obs["maximum"])))
          end)

        {{start, peak}, tail}
      end)

    peaks = Map.new(peaks)

    Enum.map(rows, fn row ->
      if (row["axis"] || row["opportunity"]) == "east_west" and
           Map.has_key?(peaks, row["control_epoch_s"]),
         do: Map.put(row, "realised_peak_rad", peaks[row["control_epoch_s"]]),
         else: row
    end)
  end

  defp policy_identity(%{body_frame: {:iers, timeline}} = options),
    do: %{
      options
      | body_frame: {:iers, Orbital.Astro.EarthOrientation.Timeline.describe(timeline)}
    }

  defp policy_identity(options), do: options

  defp json(x) when is_tuple(x), do: x |> Tuple.to_list() |> json()
  defp json(%_{} = x), do: Map.from_struct(x) |> json()
  defp json(x) when is_map(x), do: Map.new(x, fn {k, v} -> {to_string(k), json(v)} end)
  defp json(x) when is_list(x), do: Enum.map(x, &json/1)
  defp json(x) when is_atom(x) and not is_boolean(x) and not is_nil(x), do: Atom.to_string(x)
  defp json(x), do: x

  defp seal(checkpoint) do
    data = Map.delete(checkpoint, :measurement_us)
    Map.put(data, :checkpoint_digest, fingerprint(data))
  end

  defp fingerprint(term),
    do:
      :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))
      |> Base.encode16(case: :lower)
end
