defmodule Orbital.Deployment do
  @moduledoc """
  Plan LEO deployment into canonical constellation slots. See the package
  guide for input units, anchoring, model limits and replay conventions.
  """
  alias Orbital.Deployment.{Input, Weather, Drift, Windows, Replay, Orbit}
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.Epoch

  @doc "Run a deterministic deployment study. Options are :backend and :replay."
  def study!(input, opts \\ []) do
    c = Input.prepare(input, opts)
    c = Map.put(c, :table, Weather.table(c))
    arcs = if c.mode == "propulsive", do: Drift.prepare(c)

    results =
      for deadline <- c.times do
        plans =
          if arcs,
            do: Drift.plan(c, arcs, deadline),
            else: Windows.solve(Windows.prepare(c, 0.0, deadline, 1.0), c, false)

        {summary(deadline, plans), plans}
      end

    results = refine(c, results)

    selected =
      results
      |> Enum.filter(&elem(&1, 1))
      |> Enum.min_by(
        fn {summary, _} ->
          key = {summary["delta_v_m_s"], summary["makespan_s"]}
          if c.objective == "time", do: {elem(key, 1), elem(key, 0)}, else: key
        end,
        fn -> nil end
      )

    providers = %{
      "gravity" => if(c.m.j2, do: "J2", else: "point_mass"),
      "atmosphere" => if(c.drag, do: "NRLMSISE-00"),
      "backend" => to_string(c.backend),
      "integrator" => "DOP853"
    }

    report = %{
      "schema" => "deployment_study.v1",
      "input" => input,
      "design" => c.evidence,
      "epoch_s" => Epoch.to_seconds(c.epoch),
      "forecast" => weather(c.forecast),
      "providers" => providers,
      "providers_sha256" => Encoding.content_digest(providers),
      "objective" => c.objective,
      "anchor" => if(c.mode == "drag", do: "relative", else: "absolute"),
      "optimality" => "conditional on candidate grid and separable constraints",
      "trade" => Enum.map(results, &elem(&1, 0))
    }

    if selected do
      {totals, plans} = selected

      rows =
        Enum.zip_with([c.craft, plans, errors(c, plans, plans)], fn [v, p, err] ->
          schedule =
            case p do
              %{window: {s, e}} ->
                %{"high_window_s" => [s, e]}

              _ ->
                %{
                  "impulses" => Replay.impulses(p.burns),
                  "drift_altitude_km" => p.drift - Orbit.radius(),
                  "drift_decay_km" => p.loss,
                  "drag_phase_deg" => p.drag_phase
                }
            end

          Map.merge(schedule, %{
            "id" => v.id,
            "slot" => p.slot,
            "time_s" => p.t,
            "delta_v_m_s" => p.dv,
            "propellant_kg" => p.fuel,
            "predicted" => err
          })
        end)

      runs =
        if c.replay do
          for band <- c.bands,
              epochs <- if(c.mode == "drag" and c.replans != [], do: [[], c.replans], else: [[]]) do
            result = Replay.run(c, plans, band, epochs)

            base = %{
              "actual" => weather(band),
              "variant" => if(epochs == [], do: "open_loop", else: "replan"),
              "history" => result.history,
              "status" => result.status
            }

            if result.status == "complete" do
              metrics = errors(c, plans, result.states)

              output =
                Enum.zip_with(metrics, c.craft, fn err, v ->
                  Map.merge(err, %{"id" => v.id, "min_separation_km" => result.minima[v.id]})
                end)

              min_sep = Enum.min(Map.values(result.minima), fn -> nil end)

              Map.merge(base, %{
                "craft" => output,
                "min_separation_km" => min_sep,
                "status" =>
                  if(min_sep < c.separation, do: "separation_violation", else: "complete"),
                "max_phase_error_deg" => Enum.max(Enum.map(output, &abs(&1["phase_error_deg"]))),
                "mean_altitude_loss_km" =>
                  Enum.sum_by(output, & &1["altitude_loss_km"]) / length(output)
              })
            else
              Map.put(base, "reason", result[:reason])
            end
          end
        else
          []
        end

      status = if runs == [], do: "planned", else: hd(runs)["status"]

      Map.merge(report, %{
        "status" => status,
        "fleet" => totals,
        "craft" => rows,
        "replays" => runs
      })
    else
      Map.put(report, "status", "infeasible")
    end
  end

  defp refine(%{mode: "drag", refine: tol} = c, results) when tol > 0 do
    case Enum.split_while(results, fn {_, plans} -> is_nil(plans) end) do
      {_, []} ->
        results

      {misses, [{row, plans} | _] = hits} ->
        lo =
          case List.last(misses) do
            nil -> 0.0
            {prev, _} -> prev["deadline_s"]
          end

        hi = row["deadline_s"]
        {t, refined} = bisect(c, lo, hi, plans)

        if t < hi do
          misses ++ [{Map.put(summary(t, refined), "refined", true), refined} | hits]
        else
          results
        end
    end
  end

  defp refine(_, results), do: results

  defp bisect(c, lo, hi, plans) when hi - lo <= c.refine or hi <= 1, do: {hi, plans}

  defp bisect(c, lo, hi, plans) do
    mid = max(1.0, (lo + hi) / 2)

    if mid == hi or mid == lo do
      {hi, plans}
    else
      if feasible = Windows.solve(Windows.prepare(c, 0.0, mid, 1.0), c, false) do
        bisect(c, lo, mid, feasible)
      else
        bisect(c, mid, hi, plans)
      end
    end
  end

  defp weather(band) do
    identity =
      Weather.indices(band).identity
      |> Map.new(fn {k, v} -> {to_string(k), if(is_atom(v), do: to_string(v), else: v)} end)

    %{"band" => band, "identity" => identity, "sha256" => Encoding.content_digest(identity)}
  end

  defp summary(t, nil), do: %{"deadline_s" => t, "status" => "infeasible"}

  defp summary(t, plans),
    do: %{
      "deadline_s" => t,
      "status" => "planned",
      "delta_v_m_s" => Enum.sum_by(plans, & &1.dv),
      "propellant_kg" => Enum.sum_by(plans, & &1.fuel),
      "makespan_s" => Enum.max_by(plans, & &1.t).t
    }

  defp errors(c, plans, states) do
    ref = hd(states)
    first = hd(plans).slot

    Enum.zip_with([c.craft, plans, states], fn [v, p, s] ->
      {u, w} =
        if c.mode == "drag",
          do: {ref.u - first["nodal_phase_deg"], ref.w - first["raan_deg"]},
          else: {c.m.u * p.t, c.m.w * p.t}

      %{
        "phase_error_deg" => Orbit.wrap(s.u - u - p.slot["nodal_phase_deg"]),
        "raan_error_deg" => Orbit.wrap(s.w - w - p.slot["raan_deg"]),
        "altitude_km" => s.a - Orbit.radius(),
        "altitude_loss_km" => v.a - s.a,
        "relative_a_km" => s.a - ref.a,
        "relative_rate_deg_day" =>
          (elem(Orbit.rates(c.m, s.a), 0) - elem(Orbit.rates(c.m, ref.a), 0)) * 86400
      }
    end)
  end
end
