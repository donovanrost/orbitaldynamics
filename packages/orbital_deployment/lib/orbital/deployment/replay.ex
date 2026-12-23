defmodule Orbital.Deployment.Replay do
  @moduledoc false
  alias Orbital.Astro.{ForceModels.AtmosphericDrag, Propagators.Numerical, Scenario}
  alias Orbital.Foundation.{Epoch, Spacecraft, Maneuver.ImpulsiveBurn, Vector3}
  alias Orbital.Deployment.{Orbit, Weather, Windows}

  def run(c, plans, band, replans) do
    stop = Enum.max_by(plans, & &1.t).t
    epochs = Enum.filter(replans, &(&1 < stop)) ++ [stop]
    initial = {c, plans, 0.0, %{}, [], 1.0}

    Enum.reduce_while(epochs, initial, fn t, {ctx, commands, start, mins, history, scale} ->
      samples = times(ctx, start, t)

      arcs =
        Enum.zip_with(ctx.craft, commands, fn v, p -> fly(ctx, v, p, band, start, t, samples) end)

      mins = separation(arcs, mins)
      fleet = Enum.map(arcs, & &1.vehicle)

      history = [
        %{
          "from_s" => start,
          "to_s" => t,
          "density_scale" => scale,
          "commands" => Enum.map(arcs, & &1.commands)
        }
        | history
      ]

      cond do
        Enum.any?(fleet, &(&1.a < c.floor)) ->
          {:halt, failed("altitude_floor", history)}

        t == stop ->
          {:halt,
           %{status: "complete", states: fleet, minima: mins, history: Enum.reverse(history)}}

        true ->
          loss = Enum.sum_by(ctx.craft, & &1.a) - Enum.sum_by(fleet, & &1.a)

          expected =
            Enum.zip_with(ctx.craft, commands, fn v, p ->
              Windows.predicted_loss(p.profile, v, p.window, t)
            end)
            |> Enum.sum()

          scale = if expected > 0, do: scale * loss / expected, else: 0.0
          next = %{ctx | craft: fleet, slots: Enum.map(commands, & &1.slot)}

          updated =
            if scale > 0,
              do: Windows.solve(Windows.prepare(next, t, stop, scale, true), next, true)

          if updated,
            do: {:cont, {next, updated, t, mins, history, scale}},
            else: {:halt, failed("insufficient_authority", history)}
      end
    end)
  catch
    {:propagation, reason} ->
      %{status: "propagation_failed", reason: inspect(reason), history: []}
  end

  defp failed(status, history), do: %{status: status, history: Enum.reverse(history)}

  defp times(c, start, stop) do
    first = max(0, ceil((start - c.grace) / c.sample))
    last = floor((stop - c.grace) / c.sample)

    if stop < c.grace,
      do: [],
      else: Enum.uniq(for(k <- first..last//1, do: c.grace + k * c.sample) ++ [stop])
  end

  defp fly(c, v, %{burns: burns} = plan, band, _, stop, samples) do
    actions =
      for {{t, dv}, k} <- Enum.with_index(burns) do
        ImpulsiveBurn.new!(
          "burn-#{k}",
          Epoch.add(v.state.epoch, min(t, stop)),
          {0.0, dv / 1000, 0.0},
          :rtn,
          isp_s: v.isp
        )
      end

    times = Enum.sort(Enum.uniq([plan.t, stop | samples]))
    states = segment(c, v, v.state, v.low, band, 0.0, stop, times, actions)
    arrival = Map.fetch!(states, plan.t)

    %{
      vehicle: Map.merge(v, Orbit.estimate(arrival, c.m)),
      positions: Enum.map(samples, &states[&1].position_km),
      commands: %{"id" => v.id, "impulses" => impulses(burns)}
    }
  end

  defp fly(c, v, %{window: {s, e}}, band, start, stop, samples) do
    s = min(stop, max(start, s))
    e = min(stop, max(s, e))

    {last, states} =
      Enum.reduce(
        [{start, s, v.low}, {s, e, v.high}, {e, stop, v.low}],
        {v.state, %{start => v.state}},
        fn {a, b, mode}, {state, all} ->
          if b - a < 1.0e-7 do
            {state, Map.put(all, b, state)}
          else
            times = Enum.uniq(Enum.filter(samples, &(&1 > a and &1 <= b)) ++ [b])
            result = segment(c, v, state, mode, band, a, b, times, [])
            {result[b], Map.merge(all, result)}
          end
        end
      )

    %{
      vehicle: Map.merge(%{v | state: last}, Orbit.estimate(last, c.m)),
      positions: Enum.map(samples, &states[&1].position_km),
      commands: %{"id" => v.id, "high_window_s" => [s, e]}
    }
  end

  def impulses(burns),
    do: Enum.map(burns, fn {t, dv} -> %{"time_s" => t, "rtn_m_s" => [0.0, dv, 0.0]} end)

  defp segment(c, v, state, mode, band, a, b, times, actions) do
    fuel =
      if v.isp,
        do: v.mass * (1 - :math.exp(-v.cap / (Orbital.Propulsion.g0() * v.isp))),
        else: 0.0

    craft =
      Spacecraft.new!(v.id, v.mass - fuel,
        propellant_mass_kg: fuel,
        area_m2: mode.area,
        drag_coefficient: mode.cd
      )

    scenario =
      Scenario.new!(:replay, craft, state,
        duration_s: b - a,
        output_step_s: max(1, b - a),
        maneuvers: actions
      )

    drag = if c.drag, do: [{AtmosphericDrag, Weather.options(c, band)}], else: []
    forces = [{Numerical.Gravity, [degree: if(c.m.j2, do: 2, else: 0)]} | drag]

    case Numerical.propagate_at(
           scenario,
           forces,
           {Numerical.DOP853, [max_step_s: 180]},
           Enum.map(times, &(&1 - a))
         ) do
      {:ok, trajectory} -> Map.new(Enum.zip(times, trajectory.states))
      {:error, reason} -> throw({:propagation, reason})
    end
  end

  defp separation([], mins), do: mins

  defp separation([arc | rest], mins) do
    mins =
      Enum.reduce(rest, mins, fn other, acc ->
        distance =
          Enum.zip_reduce(arc.positions, other.positions, nil, fn a, b, best ->
            d = Vector3.subtract(a, b)
            min(best, Vector3.dot(d, d))
          end)

        if distance do
          d = :math.sqrt(distance)

          Enum.reduce(
            [arc.vehicle.id, other.vehicle.id],
            acc,
            &Map.update(&2, &1, d, fn old -> min(old, d) end)
          )
        else
          acc
        end
      end)

    separation(rest, mins)
  end
end
