defmodule Orbital.MissionAnalysis.Resource.NativeBattery.Kernel do
  @moduledoc false
  @nifs [prepare: 4, replay: 7, stats: 2, diagnostic_epochs: 2]
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def prepare(_, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def replay(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def stats(_, _), do: :erlang.nif_error(:nif_not_loaded)
  def diagnostic_epochs(_, _), do: :erlang.nif_error(:nif_not_loaded)
end

defmodule Orbital.MissionAnalysis.Resource.NativeBattery do
  @moduledoc """
  Optional compact finite-Sun battery evaluator. Build with `native/battery/build`
  and load the library without its platform extension on each planning VM.
  Unsupported inputs and unreserved work retain scalar callback order.
  """
  alias __MODULE__.Kernel
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Foundation.{Frame, Pointing}
  alias Orbital.MissionAnalysis.{Budget, Motion, Screening}
  alias Orbital.MissionAnalysis.Resource.{Battery, Generation.SolarArray}

  def load!(path) do
    :ok = Kernel.load(path)
    :persistent_term.put({__MODULE__, :loaded}, true)
  end

  @doc false
  def prepare(
        asset,
        [
          %{
            module: Battery,
            session:
              %Battery.Session{
                known_parameters: true,
                generation_module: SolarArray,
                generation_session: %{shadow_model: "finite_sun", unknown_panels: false} = solar
              } = session,
            boundary_status: :complete
          }
        ],
        %{resources: %{compact_replay: true}} = policy,
        state_at,
        cache
      ) do
    a = policy.horizon.start.seconds_since_j2000
    b = policy.horizon.stop.seconds_since_j2000

    with true <- :persistent_term.get({__MODULE__, :loaded}, false),
         {^state_at, refinement} <-
           cache[:contact_source] || cache[:idle_battery_source],
         true <- Battery.replay_deterministic?(session),
         {first, last} when first <= a and b <= last <- solar.coverage,
         true <-
           policy.horizon.start.scale == :utc and
             Frame.compatible?(hd(asset.trajectory.states).frame, solar.scene.frame),
         true <-
           solar.input_limit != :null and is_number(solar.irradiance) and
             is_number(solar.bus_efficiency),
         {rows, step, sun} <- Screening.battery_source(refinement, asset, solar.scene, a, b),
         body = solar.scene.body,
         gravity = Gravity.zonal_j2(body.mu_km3_s2, body.equatorial_radius_km, body.j2),
         source when not is_nil(source) <- Kernel.prepare(rows, sun, gravity, step * 1.0) do
      c = session.configuration

      model = %{
        radii: {solar.solar_radius * 1.0, body.equatorial_radius_km * 1.0},
        irradiance: solar.irradiance * 1.0,
        distance: optional(solar.reference_distance),
        input_limit: optional(solar.input_limit),
        bus: solar.bus_efficiency * 1.0,
        capacity: c["capacity_wh"] * 1.0,
        reserve: c["reserve_wh"] * 1.0,
        charge: c["charge_efficiency"] * 1.0,
        discharge: c["discharge_efficiency"] * 1.0,
        charge_limit: optional(session.charge_limit),
        discharge_limit: optional(session.discharge_limit)
      }

      %{source: source, model: model, session: session}
    else
      _ -> nil
    end
  rescue
    _ in [ArgumentError, ArithmeticError, ErlangError] -> nil
  end

  def prepare(_, _, _, _, _), do: nil
  defp optional(nil), do: nil
  defp optional(n), do: n * 1.0

  @doc false
  def grid(nil, _, _, _, _), do: nil

  def grid(ctx, segments, boundaries, step, limit) do
    edges = for t <- boundaries, into: <<>>, do: <<t::float-native>>

    result =
      Enum.reduce_while(segments, {%{}, 0, 0}, fn s, {counts, n, width} ->
        span = {s.start * 1.0, s.stop * 1.0, step}

        case Kernel.stats(span, edges) do
          nil -> {:halt, nil}
          {k, _} when k + n > limit -> {:halt, :limit}
          {k, w} -> {:cont, {Map.put(counts, {s.start, s.stop}, {span, k}), n + k, max(width, w)}}
        end
      end)

    case result do
      nil ->
        nil

      :limit ->
        {:unknown, "resource_interval_limit_exceeded"}

      {counts, n, width} ->
        {:ok,
         %{
           native: ctx,
           segments: segments,
           edges: edges,
           boundaries: boundaries,
           counts: counts,
           requested: n,
           width: width
         }}
    end
  end

  @doc false
  def advance(grid, s, {acc, cache}, scalar) do
    {span, n} = Map.fetch!(grid.counts, {s.start, s.stop})
    ctx = grid.native
    c = ctx.session.configuration

    result =
      with true <- acc.last == s.start,
           :enabled <- Budget.replay_gate(n),
           true <- cache.resource.evaluations + n <= cache.resource.policy.max_evaluations,
           load when is_number(load) and load >= 0 and load <= 1.0e12 <-
             get_in(s.mode, ["parameters", "power_load_w"]),
           phase when is_number(phase) <- c["phase_load_w"][s.phase],
           {:ok, panels} <- fixed_panels(s, ctx.session.generation_session) do
        state = acc.state
        initial = {state["energy_wh"] * 1.0, state["unserved_wh"], state["curtailed_wh"]}

        Budget.time_stage("battery_kernel", fn ->
          Kernel.replay(
            ctx.source,
            span,
            grid.edges,
            ctx.model,
            panels,
            {load * 1.0, phase * 1.0},
            initial
          )
        end)
      end

    {acc, cache, done} =
      case result do
        %{count: k} = summary when k > 0 and k <= n ->
          Budget.settle_replay!(k)
          Budget.count_stage("battery_native_" <> s.phase, k)
          {merge(acc, summary, ctx.session), update_in(cache.resource.evaluations, &(&1 + k)), k}

        _ ->
          {acc, cache, 0}
      end

    if done == n do
      {%{acc | last: s.stop}, cache}
    else
      if is_map(result), do: Budget.count_stage("battery_prefix_stop")
      if is_atom(result), do: Budget.count_stage("battery_gate_#{result}")

      Budget.time_stage("battery_scalar_" <> s.phase, fn ->
        {next, cache} = scalar.(done, {acc, cache})
        Budget.count_stage("battery_intervals_" <> s.phase, next.propagated - acc.propagated)
        {next, cache}
      end)
    end
  end

  defp fixed_panels(%{replay_identity: {:motion, origin, p, phases}} = s, solar) do
    plan = %{"source_epoch_s" => origin, "phases" => phases}

    if is_nil(p["source_phase"]) and
         Enum.all?(
           p["angular_velocity_inertial_deg_s"] ++ p["angular_acceleration_inertial_deg_s2"],
           &(&1 == 0)
         ) and
         Motion.phase_at_epoch(plan, s.start) === p and s.stop <= origin + p["ends_after_s"] do
      q = Motion.at_epoch(plan, s.start).quaternion

      {:ok,
       SolarArray.inertial_panels(solar.panels, Pointing.new!(solar.scene.frame, q).quaternion)}
    else
      :moving
    end
  end

  defp fixed_panels(_, _), do: :activity

  defp merge(acc, r, session) do
    c = session.configuration

    energy = fn
      {_, 1} -> acc.state["energy_wh"]
      {_, 2} -> c["capacity_wh"]
      {value, 0} -> value
    end

    low = energy.(r.low)

    state = %{
      "energy_wh" => energy.(r.energy),
      "unserved_wh" => r.unserved,
      "curtailed_wh" => r.curtailed
    }

    extrema =
      acc.extrema
      |> update_in(["energy_wh", "min"], &min(&1, low))
      |> update_in(["energy_wh", "max"], &max(&1, energy.(r.high)))
      |> update_in(["curtailed_wh", "max"], &max(&1, r.curtailed))

    margins =
      acc.margins
      |> update_in(["battery_reserve", "margin"], &min(&1, low - c["reserve_wh"]))
      |> update_in(["battery_energy_supply", "margin"], &min(&1, energy.(r.supply)))

    margins =
      if limit = session.discharge_limit do
        margin = limit - max(0, r.deficit)

        Map.update(
          margins,
          "battery_discharge_power",
          %{"margin" => margin, "margin_unit" => "W"},
          fn old ->
            %{old | "margin" => min(old["margin"], margin)}
          end
        )
      else
        margins
      end

    %{
      acc
      | state: state,
        extrema: extrema,
        margins: margins,
        propagated: acc.propagated + r.count,
        last: r.last,
        statuses: Enum.uniq(["supported" | acc.statuses])
    }
  end
end
