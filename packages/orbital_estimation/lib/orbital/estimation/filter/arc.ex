defmodule Orbital.Estimation.Filter.Arc do
  @moduledoc false
  alias Orbital.Estimation.Problem
  alias Orbital.Foundation.Matrix
  alias Orbital.Astro.StateCovariance.ProcessNoise, as: Noise
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.Epoch

  # Restart local STMs within bounded windows even for a fixed nominal orbit.
  def window(p, t, x, times) do
    {s, _} = Problem.scenario(p, x)
    initial = %{s.initial_state | epoch: Epoch.shift(s.initial_state.epoch, t)}
    duration = List.last(times) - t
    s = %{s | initial_state: initial, duration_s: duration}

    samples_per_step = if match?({:ric, _, _}, p.noise), do: 2, else: 1
    segments = if p.noise, do: ceil(duration / p.noise_step) + length(times), else: length(times)

    with :ok <-
           Numerical.Variational.budget(
             samples_per_step * segments * 6 * (6 + length(p.force_parameters))
           ) do
      sample(p, s, t, x, times)
    end
  end

  defp sample(p, s, t, x, times) do
    intervals =
      Enum.map_reduce(times, t, fn stop, start ->
        count = if p.noise, do: max(1, ceil((stop - start) / p.noise_step)), else: 1

        ends =
          for i <- 1..count,
              do: if(i == count, do: stop, else: start + (stop - start) * i / count)

        {{stop, ends}, stop}
      end)
      |> elem(0)

    ends = Enum.flat_map(intervals, &elem(&1, 1))

    mids =
      if match?({:ric, _, _}, p.noise),
        do: Enum.zip_with([t | ends], ends, &((&1 + &2) / 2)),
        else: []

    times_all = Enum.sort(Enum.uniq(ends ++ mids))

    with {:ok, arc} <-
           Numerical.propagate_variational_at(
             s,
             p.forces,
             p.integrator,
             Enum.map(times_all, &(&1 - t)),
             parameters: p.force_parameters
           ) do
      samples =
        Map.new(Enum.zip([times_all, arc.trajectory.states, arc.stm]), fn {time, st, m} ->
          {time, {st, m}}
        end)

      {:ok,
       %{
         samples: samples,
         force_descriptions: arc.trajectory.assumptions.forces,
         intervals: Map.new(intervals),
         remaining: length(intervals),
         previous: nil,
         x: x,
         t: t
       }}
    end
  end

  def transition(p, w, t) do
    n = length(p.x)
    init = {:ok, Matrix.identity(n), nil, w.previous, w.t, 0}

    Enum.reduce_while(Map.fetch!(w.intervals, t), init, fn stop,
                                                           {:ok, total, q, prev, start, noise_us} ->
      {_, packed} = Map.fetch!(w.samples, stop)
      rows = Enum.chunk_every(packed, 6 + length(p.force_parameters))

      current =
        Enum.map(rows, &(&1 ++ Matrix.zeros(length(p.mids)))) ++ Enum.drop(Matrix.identity(n), 6)

      local = if prev, do: Matrix.right_solve(current, prev), else: {:ok, current}

      with {:ok, f} <- local,
           {us, {:ok, q}} <- timed_noise(p, w, start, stop, f, q) do
        {:cont, {:ok, Matrix.multiply(f, total), q, current, stop, noise_us + us}}
      else
        {_, {:error, _} = e} -> {:halt, e}
        e -> {:halt, e}
      end
    end)
    |> case do
      {:ok, f, q, prev, _, noise_us} ->
        {state, _} = Map.fetch!(w.samples, t)
        ref = Problem.state_vector(state) ++ Enum.drop(w.x, 6)

        {:ok, f, q, w.x, ref, noise_us,
         %{w | t: t, previous: prev, x: ref, remaining: w.remaining - 1}}

      e ->
        e
    end
  end

  defp timed_noise(%{noise: nil}, _, _, _, _, _), do: {0, {:ok, nil}}

  defp timed_noise(%{profile: true, noise: spec}, w, a, b, f, old),
    do: :timer.tc(fn -> noise(spec, w, a, b, f, old) end)

  defp timed_noise(%{noise: spec}, w, a, b, f, old), do: {0, noise(spec, w, a, b, f, old)}

  defp noise(spec, w, a, b, f, old) do
    mid =
      case spec do
        {:ric, _, _} ->
          {s, _} = Map.fetch!(w.samples, (a + b) / 2)
          {s.position_km, s.velocity_km_s}

        _ ->
          nil
      end

    with {:ok, inc} <- Noise.factor(spec, b - a, mid, f) do
      {:ok,
       if(old,
         do:
           Orbital.Foundation.SquareRoot.lower_factor(Matrix.join(Matrix.multiply(f, old), inc)),
         else: inc
       )}
    end
  end
end
