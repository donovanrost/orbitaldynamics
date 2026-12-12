defmodule Orbital.Estimation.Filter.SigmaArc do
  @moduledoc false
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Astro.StateCovariance.ProcessNoise
  alias Orbital.Estimation.Filter.Sigma
  alias Orbital.Estimation.Problem
  alias Orbital.Foundation.{Epoch, Matrix}

  def predict(p, a, stop) do
    dt = stop - a.t
    times = if match?({:ric, _, _}, p.noise), do: [dt / 2, dt], else: [dt]
    width = 6 + length(p.force_parameters)
    weights = Sigma.weights(a.factor, p.options.sigma_points)
    points = Sigma.points(a.x, a.factor, weights)
    keys = Enum.map(points, fn x -> Enum.take(x, width) |> Enum.map(&(&1 * 1.0)) end)

    with {:ok, arcs, descriptions} <- trajectories(p, a.t, Enum.uniq(keys), times),
         values = Enum.map(keys, &Map.fetch!(arcs, &1)[dt]),
         {mean, odd, even} = Sigma.moments(values, weights),
         {:ok, q} <- noise(p, a, dt, arcs, hd(keys), width, odd) do
      # Constant coordinates propagate identically. Copy their exact means
      # and factor rows to avoid cancellation for small parameter uncertainty.
      n = length(a.x) - 6
      mean = mean ++ Enum.drop(a.x, 6)
      odd = odd ++ Enum.drop(a.factor, 6)
      even = even ++ List.duplicate(Matrix.zeros(length(hd(even))), n)

      extra =
        if q,
          do:
            Matrix.join(
              even,
              q ++ List.duplicate(Matrix.zeros(length(hd(q))), length(a.x) - length(q))
            ),
          else: even

      {:ok, mean, odd, extra, descriptions}
    end
  end

  defp trajectories(p, t, keys, times) do
    # Short measurement intervals often fit in one accepted step. Each member
    # still uses its own embedded error estimate, contact stops and step cap.
    integrator = initial_step(p.integrator, List.last(times))

    scenarios =
      Enum.map(keys, fn key ->
        {s, _} = Problem.scenario(p, key)
        state = %{s.initial_state | epoch: Epoch.shift(s.initial_state.epoch, t)}
        s = %{s | initial_state: state, duration_s: List.last(times)}

        {key, s}
      end)

    case {times, integrator, p.force_parameters} do
      {[dt], {Numerical.DOP853, opts}, []} ->
        if Keyword.get(opts, :retain_steps, 0) == 0 do
          endpoints(scenarios, p.forces, integrator, dt)
        else
          sample(scenarios, p.forces, integrator, times)
        end

      _ ->
        sample(scenarios, p.forces, integrator, times)
    end
  end

  # For a common spacecraft the fleet shares force preparation. When force
  # coefficients vary by sigma point, direct sampled arcs avoid per-item
  # checkpoint construction. The centre also supplies the force descriptions.
  defp endpoints([{key, center} | others], forces, integrator, dt) do
    {keys, members} = Enum.unzip(others)
    states = Enum.map(members, & &1.initial_state)
    jobs = Enum.with_index(states, fn _, i -> {i, 0, 0, 2} end)
    config = %{scenario: %{center | output_step_s: dt}, forces: forces, integrator: integrator}

    with {:ok, arc} <- Numerical.propagate_at(center, forces, integrator, [dt]),
         seed = %{key => %{dt => Problem.state_vector(hd(arc.states))}},
         {:ok, results} <-
           Numerical.propagate_many(Numerical.descriptor(center), [config], states, jobs),
         {:ok, acc} <- collect_endpoints(keys, results, dt, seed) do
      {:ok, acc, arc.assumptions.forces}
    end
  end

  defp collect_endpoints([], [], _, acc), do: {:ok, acc}

  defp collect_endpoints([key | keys], [{:ok, %{states: [_, st]}} | rest], dt, acc),
    do: collect_endpoints(keys, rest, dt, Map.put(acc, key, %{dt => Problem.state_vector(st)}))

  defp collect_endpoints(_, [{:error, reason, _} | _], _, _), do: {:error, reason}

  defp sample(scenarios, forces, integrator, times) do
    Enum.reduce_while(scenarios, {:ok, %{}, nil}, fn {key, s}, {:ok, acc, descriptions} ->
      case Numerical.propagate_at(s, forces, integrator, times) do
        {:ok, arc} ->
          samples =
            Map.new(Enum.zip(times, arc.states), fn {time, st} ->
              {time, Problem.state_vector(st)}
            end)

          {:cont, {:ok, Map.put(acc, key, samples), descriptions || arc.assumptions.forces}}

        error ->
          {:halt, error}
      end
    end)
  end

  defp initial_step({Numerical.DOP853, opts}, dt) when dt <= 30 and is_list(opts),
    do: {Numerical.DOP853, Keyword.put_new(opts, :initial_step_s, dt)}

  defp initial_step(integrator, _), do: integrator

  defp noise(%{noise: nil}, _, _, _, _, _, _), do: {:ok, nil}

  defp noise(p, a, dt, arcs, center, width, odd) do
    {frame, _, rates} = p.noise

    mid =
      if frame == :ric do
        {r, v} = Enum.split(arcs[center][dt / 2], 3)
        {List.to_tuple(r), List.to_tuple(v)}
      end

    identity = Matrix.identity(length(p.x))

    if Enum.take(rates, width - 6) |> Enum.any?(&(&1 > 0)) do
      # Only the force-parameter walk needs a dynamical sensitivity. Biases
      # have identity columns and stochastic acceleration needs no transition.
      initial = Enum.take(a.factor, width) |> Enum.map(&Enum.take(&1, width))
      evolved = (Enum.take(odd, 6) |> Enum.map(&Enum.take(&1, width))) ++ Enum.drop(initial, 6)

      with {:ok, physical} <- Matrix.right_solve(evolved, initial) do
        pad = Matrix.zeros(length(p.x) - width)
        transition = Enum.map(physical, &(&1 ++ pad)) ++ Enum.drop(identity, width)
        ProcessNoise.factor(p.noise, dt, mid, transition)
      end
    else
      ProcessNoise.factor(p.noise, dt, mid, identity)
    end
  end
end
