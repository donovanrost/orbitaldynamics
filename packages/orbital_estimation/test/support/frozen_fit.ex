# Pre-port ground reference. Keep the independent Foundation factorization.
defmodule Orbital.Estimation.FrozenLinearization do
  @moduledoc false
  alias Orbital.Estimation.Problem
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.SquareRoot
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Estimation.GNSS

  def run(p, x, updates) do
    {s, params} = Problem.scenario(p, x)
    {prop_us, arc} = timed(p.profile, fn -> propagate(p, s) end)

    with {:ok, states, matrices, descriptions} <- arc do
      {factor, prior_cost} = prior(p, x)
      init = %{factor: factor, records: [], sum: 0.0, count: 0, qr_us: 0}

      {eval_us, pass} =
        timed(p.profile, fn ->
          Enum.reduce_while(p.obs, {:ok, init}, fn o, {:ok, acc} ->
            case evaluate(o, p, states, matrices, params, updates, acc) do
              {:ok, _} = ok -> {:cont, ok}
              e -> {:halt, e}
            end
          end)
        end)

      with {:ok, a} <- pass do
        records = Enum.reverse(a.records)
        accepted = for r <- records, r.status == :accepted, do: r.index
        counts = Enum.frequencies_by(records, & &1.status)

        summary = %{
          prior_cost: prior_cost,
          wrms: if(a.count > 0, do: :math.sqrt(a.sum / a.count)),
          accepted: length(accepted),
          edited: Map.get(counts, :edited, 0),
          invalid: Map.get(counts, :invalid, 0),
          propagation_us: prop_us,
          evaluation_us: eval_us - a.qr_us,
          qr_us: a.qr_us
        }

        {:ok,
         %{
           scenario: s,
           parameters: params,
           records: records,
           matrices: matrices,
           reporting_states: Map.take(states, p.output_epochs),
           force_descriptions: descriptions,
           accepted: accepted,
           cost: prior_cost + a.sum,
           summary:
             if(p.profile,
               do: summary,
               else: Map.drop(summary, [:propagation_us, :evaluation_us, :qr_us])
             ),
           factor: a.factor
         }}
      end
    end
  end

  def timed(true, fun), do: :timer.tc(fun)
  def timed(false, fun), do: {0, fun.()}

  defp propagate(%{offsets: []}, _), do: {:ok, %{}, %{}, []}

  defp propagate(p, s) do
    with {:ok, result} <-
           Numerical.propagate_variational_at(s, p.forces, p.integrator, p.offsets,
             parameters: p.force_parameters
           ) do
      width = 6 + length(p.force_parameters)

      samples =
        Enum.zip([p.offsets, result.trajectory.states, result.stm])
        |> Map.new(fn {t, s, m} -> {t, {s, Enum.chunk_every(m, width)}} end)

      {states, matrices} =
        Enum.reduce(p.epochs, {%{}, %{}}, fn {epoch, t}, {ss, ms} ->
          {state, m} = Map.fetch!(samples, t)
          {Map.put(ss, epoch, %{state | epoch: epoch}), Map.put(ms, epoch, m)}
        end)

      {:ok, states, matrices, result.trajectory.assumptions.forces}
    end
  end

  defp prior(p, x) do
    factor = SquareRoot.new(length(x))

    if p.prior do
      w = Matrix.forward(p.prior.lower, Matrix.sub(p.prior.mean, x))
      {accumulate(factor, p.prior.rows, w, p.scales), Matrix.dot(w, w)}
    else
      {factor, 0.0}
    end
  end

  defp accumulate(factor, rows, w, scales) do
    Enum.zip(rows, w)
    |> Enum.reduce(factor, fn {row, b}, f ->
      SquareRoot.add(f, Matrix.times(row, scales) ++ [b])
    end)
  end

  defp evaluate(o, p, states, matrices, params, updates, a) do
    m = o.measurement

    record = Orbital.Estimation.Result.record(o)

    result =
      if m.enabled,
        do: o.model.evaluate(m, states, params),
        else: :disabled

    case result do
      :disabled ->
        {:ok, %{a | records: [Map.put(record, :status, :disabled) | a.records]}}

      {:invalid, reason} ->
        {:ok,
         %{a | records: [Map.merge(record, %{status: :invalid, reason: reason}) | a.records]}}

      {:error, reason} ->
        {:error, {:measurement, o.index, reason}}

      {:ok, e} ->
        process(o, e, p, matrices, updates, a, record)
    end
  end

  defp process(o, e, p, matrices, updates, a, record) do
    m = o.measurement
    n = length(m.observed)

    with true <- Matrix.vector?(Map.get(e, :predicted), n),
         r = Orbital.Estimation.Measurement.difference(m, m.observed, e.predicted),
         true <- Matrix.vector?(r, n) do
      w = Matrix.forward(o.lower, r)
      d = Matrix.dot(w, w)
      edited = p.editing and updates >= p.warmup and d > Map.fetch!(p.thresholds, n)
      raw = if m.raw_transform, do: Matrix.mv(m.raw_transform, r), else: r

      rec =
        %{
          record
          | raw: raw,
            whitened: if(m.raw_lower, do: Matrix.forward(m.raw_lower, raw), else: w),
            mahalanobis_squared: d
        }
        |> Map.put(:status, if(edited, do: :edited, else: :accepted))

      a = %{a | records: [rec | a.records]}

      if edited do
        {:ok, a}
      else
        with {:ok, h} <- design(o, e, p, matrices, n) do
          {us, f} =
            timed(p.profile, fn ->
              accumulate(a.factor, Matrix.whiten_rows(o.whitening, h), w, p.scales)
            end)

          {:ok, %{a | factor: f, qr_us: a.qr_us + us, sum: a.sum + d, count: a.count + n}}
        end
      end
    else
      _ -> {:error, {:measurement, o.index, :invalid_prediction}}
    end
  end

  defp design(%{model: GNSS, measurement: %{epochs: [epoch]}}, _, %{mids: []}, matrices, n),
    do: {:ok, Enum.take(Map.fetch!(matrices, epoch), n)}

  defp design(o, e, p, matrices, n) do
    blocks = Map.get(e, :state_partials)
    direct = Map.get(e, :parameter_partials, %{})

    with true <- is_list(blocks) and is_map(direct),
         true <-
           Enum.all?(direct, fn {k, v} ->
             Map.has_key?(o.measurement.parameters, k) and Matrix.vector?(v, n)
           end),
         true <-
           Enum.all?(blocks, fn
             {t, h} -> Map.has_key?(matrices, t) and Matrix.shape?(h, n, 6)
             _ -> false
           end) do
      blank = List.duplicate(List.duplicate(0.0, 6 + length(p.force_parameters)), n)

      h =
        Enum.reduce(blocks, blank, fn {t, b}, a ->
          Enum.zip_with(a, Matrix.multiply(b, matrices[t]), &Matrix.plus/2)
        end)

      {:ok,
       Enum.with_index(h, fn row, i ->
         row ++ Enum.map(p.mids, fn k -> if v = direct[k], do: Enum.at(v, i), else: 0.0 end)
       end)}
    else
      _ -> {:error, {:measurement, o.index, :invalid_partials}}
    end
  end
end

defmodule Orbital.Estimation.FrozenFit do
  @moduledoc false
  alias Orbital.Estimation.{Problem, Result}
  alias Orbital.Estimation.FrozenLinearization, as: Linearization
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.SquareRoot
  alias Orbital.Astro.Scenario
  def estimate(scenario, forces, measurements, opts \\ [])

  def estimate(%Scenario{} = s, forces, measurements, opts)
      when is_list(measurements) and is_list(forces) do
    with {:ok, p} <- Problem.prepare(s, forces, measurements, opts),
         do: iterate(p, p.x, 0, [], nil, 0, nil)
  rescue
    ArithmeticError -> {:error, :numerical_overflow}
  end

  def estimate(_, _, _, _), do: {:error, :invalid_estimation_problem}

  defp iterate(p, x, updates, history, previous, increases, initial) do
    with {:ok, fit} <- Linearization.run(p, x, updates),
         {solve_us, {:ok, step, norm, upper}} <-
           Linearization.timed(p.profile, fn -> SquareRoot.solution(fit.factor) end) do
      initial =
        initial || %{residuals: Enum.map(fit.records, & &1.raw), forces: fit.force_descriptions}

      stable = previous != nil and previous == fit.accepted

      increases =
        if stable and hd(history).normalized_correction >= 1 and
             fit.cost > hd(history).cost * (1 + 1.0e-12), do: increases + 1, else: 0

      entry = Map.merge(fit.summary, %{cost: fit.cost, normalized_correction: norm})
      entry = if p.profile, do: Map.put(entry, :solution_us, solve_us), else: entry
      history = [entry | history]
      converged = stable and norm < p.tolerance and (not p.editing or updates >= p.warmup)

      cond do
        increases >= p.divergence_limit ->
          {:error, {:diverged, Enum.reverse(history)}}

        converged or updates >= p.max_iterations ->
          started = System.monotonic_time(:microsecond)
          covariance = SquareRoot.covariance(upper, p.scales)

          mapped =
            Map.new(p.output_epochs, fn e ->
              {e, Result.map_covariance(covariance, Map.fetch!(fit.matrices, e))}
            end)

          statistics = Result.statistics(fit.records)

          history =
            if p.profile,
              do: [
                Map.update!(
                  entry,
                  :solution_us,
                  &(&1 + System.monotonic_time(:microsecond) - started)
                )
                | tl(history)
              ],
              else: history

          {:ok,
           %Result{
             initial_residuals: initial.residuals,
             reporting_states: fit.reporting_states,
             configuration: Problem.configuration(p, initial.forces),
             state: fit.scenario.initial_state,
             parameters: fit.parameters,
             parameter_order: p.ids,
             covariance: covariance,
             correlation: Matrix.correlation(covariance),
             mapped_covariances: mapped,
             residuals: fit.records,
             statistics: statistics,
             history: Enum.reverse(history),
             evaluations: updates + 1,
             updates: updates,
             termination: if(converged, do: :converged, else: :max_iterations)
           }}

        true ->
          iterate(
            p,
            Matrix.plus(x, Matrix.times(step, p.scales)),
            updates + 1,
            history,
            fit.accepted,
            increases,
            initial
          )
      end
    else
      {_, {:error, _} = error} -> error
      error -> error
    end
  end
end
