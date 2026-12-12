defmodule Orbital.Astro.Propagators.Numerical.Covariance do
  @moduledoc """
  A variational trajectory with sampled square-root covariances. Dense DOP853
  queries take elapsed seconds from the seed epoch. Noise factors live on a
  fixed grid anchored at that epoch; output samples never become noise nodes.
  """
  alias Orbital.Astro.{Scenario, StateCovariance}
  alias Orbital.Astro.Propagators.Numerical
  alias Numerical.{DenseEphemeris, Variational}
  alias Orbital.Astro.StateCovariance.ProcessNoise
  alias Orbital.Foundation.{Arguments, Epoch, Matrix, SquareRoot}

  defstruct [:trajectory, :covariances, :seed, :nodes, :step, :noise, :duration]

  @behaviour Orbital.Astro.Propagator
  @impl true
  def id, do: "numerical.covariance"
  @impl true
  def capabilities, do: %{state_transition_matrix: true, covariance: :cartesian_first_order}

  @impl true
  def propagate(scenario, opts) do
    integrator = Keyword.get(opts, :integrator, {Numerical.DOP853, [retain_steps: 65536]})
    k = opts[:margin_sigmas]

    with %StateCovariance{} = seed <- opts[:seed],
         forces when is_list(forces) <- opts[:forces],
         true <- is_nil(k) or (Arguments.finite_number?(k) and k > 0),
         {:ok, r} <-
           propagate(
             scenario,
             forces,
             integrator,
             seed,
             Keyword.drop(opts, [:seed, :forces, :integrator, :margin_sigmas])
           ) do
      assumptions = Map.put(r.trajectory.assumptions, :covariance_solution, {r, k})
      {:ok, %{r.trajectory | assumptions: assumptions}}
    else
      {:error, _} = e -> e
      _ -> {:error, :invalid_covariance_configuration}
    end
  end

  @doc "Cartesian matrix and quasi-inertial RTN sigmas at each requested epoch."
  def reporting_rows(%__MODULE__{} = r) do
    Enum.zip_with(r.trajectory.states, r.covariances, fn state, c ->
      {:ok, local} = StateCovariance.to_local(c, state, :rtn, :inertial, nil)

      %{
        epoch: state.epoch,
        frame: c.frame,
        parameters: c.parameters,
        units: ~w(km km km km/s km/s km/s) ++ Enum.map(c.parameters, &parameter_unit/1),
        covariance: StateCovariance.matrix(c),
        rtn_kinematics: :inertial,
        rtn_sigmas: Enum.take(local.factor, 6) |> Enum.map(&:math.sqrt(Matrix.dot(&1, &1)))
      }
    end)
  end

  defp parameter_unit({:maneuver, _, n}) when n in [:start, :epoch, :duration], do: "s"
  defp parameter_unit({:maneuver, _, n}) when n in [:dv_1, :dv_2, :dv_3], do: "km/s"
  defp parameter_unit({:maneuver, _, :thrust}), do: "N"
  defp parameter_unit(_), do: "1"

  def propagate(
        %Scenario{} = s,
        forces,
        integrator,
        %StateCovariance{parameters: parameters} = seed,
        opts
      )
      when is_list(parameters) and is_list(opts) do
    n = 6 + length(seed.parameters)

    with true <-
           Keyword.keyword?(opts) and
             Keyword.keys(opts) --
               [:times, :noise_step_s, :process_noise, :parameter_walk, :partials] == [],
         true <-
           seed.epoch == s.initial_state.epoch and seed.frame == s.initial_state.frame and
             seed.axes == :cartesian and seed.kinematics == :inertial,
         true <- Matrix.shape?(seed.factor, n, n),
         step = Keyword.get(opts, :noise_step_s, 60),
         true <- Arguments.finite_number?(step) and step > 0,
         {:ok, noise} <-
           ProcessNoise.build(
             opts[:process_noise],
             Keyword.get(opts, :parameter_walk, %{}),
             seed.parameters
           ),
         :ok <-
           if(noise && s.maneuvers != [],
             do: {:error, :unsupported_maneuver_process_noise},
             else: :ok
           ),
         {:ok, times} <- offsets(s, opts, n),
         duration = List.last(times),
         count = if(noise, do: node_index(duration, step), else: 0),
         :ok <- Variational.budget((count + length(times)) * n * n),
         nodes = Enum.map(1..count//1, &(&1 * step)),
         queries = Enum.uniq(times ++ nodes),
         mids = midpoints(queries, noise, step),
         {:ok, grid, mesh} <- sample_grid(integrator, queries ++ mids, duration, n),
         :ok <- Variational.budget(length(grid) * 6 * n),
         {:ok, arc} <-
           Numerical.covariance_variational_at(
             s,
             forces,
             integrator,
             [parameters: seed.parameters, partials: Keyword.get(opts, :partials, :analytic)],
             grid,
             mesh
           ),
         samples =
           Map.new(Enum.zip([grid, arc.trajectory.states, arc.stm]), fn {t, st, m} ->
             {t, {st, m}}
           end),
         source = fn t -> {:ok, Map.fetch!(samples, t)} end,
         result = %__MODULE__{
           seed: seed,
           noise: noise,
           step: step,
           trajectory: arc.trajectory,
           duration: duration
         },
         {:ok, anchors} <- anchors(result, nodes, source),
         result = %{result | nodes: anchors},
         {:ok, outputs} <- map_ok(times, &query(result, &1, source)) do
      states = Enum.map(times, fn t -> samples |> Map.fetch!(t) |> elem(0) end)
      covariances = Enum.zip_with(outputs, states, fn c, state -> %{c | epoch: state.epoch} end)
      {:ok, %{result | trajectory: %{arc.trajectory | states: states}, covariances: covariances}}
    else
      false -> {:error, :invalid_covariance_configuration}
      e -> e
    end
  end

  def propagate(_, _, _, _, _), do: {:error, :invalid_covariance_configuration}

  defp offsets(s, opts, n) do
    times =
      Keyword.get_lazy(opts, :times, fn ->
        count = Scenario.last_sample_index(s.duration_s, s.output_step_s) + 1

        if Variational.budget(count * n * n) == :ok,
          do: Scenario.sample_times(s.duration_s, s.output_step_s)
      end)

    if is_list(times) and times != [] and
         Enum.all?(times, &(Arguments.finite_number?(&1) and &1 >= 0 and &1 <= s.duration_s)) and
         times == Enum.sort(times), do: {:ok, times}, else: {:error, :invalid_sample_offsets}
  end

  # A fixed-step integrator stops at each requested time. Keep an independent
  # grid for its continuation cursor, so an extra query cannot split an RK step.
  defp sample_grid({Numerical.RK4, settings}, queries, duration, n) when is_list(settings) do
    step = Keyword.get(settings, :max_step_s, 60)

    with true <- Arguments.finite_number?(step) and step > 0,
         count = node_index(duration, step),
         :ok <- Variational.budget((count + length(queries)) * 6 * n) do
      fixed = [duration | Enum.map(0..count, &(&1 * step))]
      {:ok, Enum.sort(Enum.uniq(fixed ++ queries)), MapSet.new(fixed)}
    else
      false -> {:error, :invalid_integrator}
      e -> e
    end
  end

  defp sample_grid(_, queries, _, _), do: {:ok, Enum.sort(Enum.uniq([0 | queries])), :all}

  defp node_index(t, step) do
    i = floor(t / step)

    cond do
      i * step > t -> i - 1
      (i + 1) * step <= t -> i + 1
      true -> i
    end
  end

  defp midpoints(times, {:ric, _, _}, step) do
    for t <- times, t > 0 do
      i = node_index(t, step)
      previous = if(i * step == t, do: (i - 1) * step, else: i * step)
      (previous + t) / 2
    end
  end

  defp midpoints(_, _, _), do: []

  defp anchors(r, stops, source) do
    first = {0, nil, r.seed.factor}

    Enum.reduce_while(stops, {:ok, [first]}, fn t, {:ok, [prev | _] = acc} ->
      with {:ok, {_, flat}} <- source.(t),
           psi = transition(flat, r.seed),
           {:ok, g} <- advance(r, prev, t, psi, source) do
        {:cont, {:ok, [{t, psi, g} | acc]}}
      else
        e -> {:halt, e}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, rows |> Enum.reverse() |> List.to_tuple()}
      e -> e
    end
  end

  defp transition(flat, seed) do
    n = 6 + length(seed.parameters)
    Enum.chunk_every(flat, n) ++ Enum.drop(Matrix.identity(n), 6)
  end

  defp advance(%{noise: nil}, {_, nil, g}, _, psi, _), do: {:ok, Matrix.multiply(psi, g)}

  defp advance(r, {a, prev, g}, t, psi, source) do
    with {:ok, local} <- if(prev, do: Matrix.right_solve(psi, prev), else: {:ok, psi}),
         {:ok, mid} <- midpoint(r.noise, source, (a + t) / 2),
         {:ok, q} <- ProcessNoise.factor(r.noise, t - a, mid, local) do
      {:ok, SquareRoot.lower_factor(Matrix.join(Matrix.multiply(local, g), q))}
    end
  end

  defp midpoint({:ric, _, _}, source, t) do
    with {:ok, {s, _}} <- source.(t), do: {:ok, {s.position_km, s.velocity_km_s}}
  end

  defp midpoint(_, _, _), do: {:ok, nil}

  @doc "Query a retained dense variational ephemeris within the requested output span."
  def at(%__MODULE__{} = r, t) when is_number(t) and t >= 0 and t <= r.duration do
    case r.trajectory.assumptions do
      %{dense_ephemeris: e} ->
        query(r, t, fn offset ->
          epoch = e.origin + offset

          with {:ok, st} <- DenseEphemeris.at(e, epoch),
               {:ok, m} <- DenseEphemeris.stm_at(e, epoch),
               do: {:ok, {st, m}}
        end)

      _ ->
        {:error, :dense_ephemeris_unavailable}
    end
  end

  def at(_, _), do: {:error, :outside_covariance_coverage}

  defp query(r, t, source) do
    i = if r.noise, do: min(node_index(t, r.step), tuple_size(r.nodes) - 1), else: 0
    {a, _, g} = anchor = elem(r.nodes, i)

    with {:ok, g} <-
           if(t == a and r.noise != nil, do: {:ok, g}, else: evaluate(r, anchor, t, source)) do
      {:ok, %{r.seed | epoch: Epoch.shift(r.seed.epoch, t), factor: g}}
    end
  end

  defp evaluate(r, anchor, t, source) do
    with {:ok, {_, flat}} <- source.(t),
         do: advance(r, anchor, t, transition(flat, r.seed), source)
  end

  defp map_ok(xs, f) do
    Enum.reduce_while(xs, {:ok, []}, fn x, {:ok, acc} ->
      case f.(x) do
        {:ok, y} -> {:cont, {:ok, [y | acc]}}
        e -> {:halt, e}
      end
    end)
    |> case do
      {:ok, ys} -> {:ok, Enum.reverse(ys)}
      e -> e
    end
  end
end
