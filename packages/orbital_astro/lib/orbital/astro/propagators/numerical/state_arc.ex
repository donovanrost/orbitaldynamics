defmodule Orbital.Astro.Propagators.Numerical.StateArc do
  @moduledoc false
  alias Orbital.Astro.{Propagators.Numerical, Scenario}
  alias Numerical.{DOP853, NativeForces, Native, Samples}
  alias Orbital.Foundation.Epoch

  # Select only after ordinary force, state and maneuver preparation. Never
  # retry a native failure on the scalar path.
  def collect(
        times,
        s,
        %{integrator: {DOP853, controller}, prepared_forces: forces, rhs: rhs} = row,
        nil
      )
      when is_function(rhs, 3) or
             (is_tuple(rhs) and tuple_size(rhs) == 2 and is_function(elem(rhs, 0), 3)) do
    settings = controller.settings
    r = s.initial_state.position_km
    v = s.initial_state.velocity_km_s

    if eligible_grid?(times, s, row.last_index) and floats?(r) and floats?(v) and
         settings.max_steps <= 0xFFFF_FFFF_FFFF_FFFF and
         settings.retain_steps <= 0xFFFF_FFFF_FFFF_FFFF and
         Enum.all?(
           [
             s.duration_s,
             settings.abs_position_km,
             settings.abs_velocity_km_s,
             settings.rel,
             settings.min_step_s,
             settings.max_step_s,
             settings.initial_step_s
           ],
           &representable?/1
         ) do
      with payload when payload != :scalar <- NativeForces.encode(forces),
           result when result != :scalar <-
             run(Samples.initial(s, row.integrator), payload, targets(times, s)) do
        result
      else
        :scalar -> scalar(times, s, row, nil)
      end
    else
      scalar(times, s, row, nil)
    end
  end

  def collect(times, s, row, plan), do: scalar(times, s, row, plan)

  defp targets(:uniform, s), do: Scenario.sample_times(s.duration_s, s.output_step_s)
  defp targets(times, _), do: times

  defp eligible_grid?(:uniform, s, last),
    do:
      last < Numerical.limits().output_epochs and s.duration_s > 0 and
        representable?(s.output_step_s)

  defp eligible_grid?(times, _, _),
    do: List.last(times) > 0 and Enum.all?(times, &representable?/1)

  defp floats?({x, y, z}), do: is_float(x) and is_float(y) and is_float(z)
  defp representable?(x), do: is_nil(x) or is_float(x) or abs(x) <= 9_007_199_254_740_992

  defp run(c, payload, targets) do
    seed = c.state

    case Native.propagate(
           c.y,
           {c.origin, c.duration},
           payload,
           c.controller.settings,
           c.contact_stops,
           targets
         ) do
      {:ok, result, _shared} -> finish(c, seed, targets, result)
      {:ok, result} -> finish(c, seed, targets, result)
      {:error, :invalid_position} -> {:error, {:invalid_state, :position_km}}
      error -> error
    end
  end

  defp finish(c, seed, targets, {pairs, stats, history}) do
    states =
      Enum.zip_with(targets, pairs, fn t, {r, v} ->
        %{seed | position_km: r, velocity_km_s: v, epoch: Epoch.add(seed.epoch, t)}
      end)

    settings = c.controller.settings

    stats = %{
      stats
      | min_h: seconds(stats.min_h, settings),
        max_h: seconds(stats.max_h, settings)
    }

    last = %{
      c
      | controller: %{c.controller | stats: stats},
        retained: history,
        state: List.last(states),
        elapsed_s: List.last(targets)
    }

    {:ok, states, last}
  end

  # Compact study artifacts distinguish supplied integer bounds from
  # computed floating durations, including equal-valued hard landings.
  defp seconds(nil, _), do: nil
  defp seconds({:computed, h}, _), do: h
  defp seconds({key, _}, settings), do: Map.fetch!(settings, key)

  def scalar(:uniform, s, row, plan), do: Samples.collect(s, row.rhs, row.integrator, plan)

  def scalar(times, s, row, plan),
    do:
      Samples.collect_times(
        times,
        Samples.initial(s, row.integrator, plan),
        row.rhs,
        elem(row.integrator, 0)
      )
end
