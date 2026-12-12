defmodule Orbital.Estimation.Filter do
  @moduledoc """
  Sequential orbit determination with correlated vector observations. See the
  package README for covariance ordering, process noise, and retention options.
  """
  alias Orbital.Astro.Scenario
  alias Orbital.Foundation.{Arguments, Epoch}
  alias Orbital.Estimation.{Problem, Result}
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.SquareRoot
  alias Orbital.Estimation.Filter.{Arc, Observation, Sigma, SigmaArc}
  alias Orbital.Astro.StateCovariance.ProcessNoise, as: Noise
  alias Orbital.Estimation.Filter.Result, as: FilterResult

  @integrator {Orbital.Astro.Propagators.Numerical.DOP853,
               [
                 max_step_s: 30,
                 rel: 1.0e-13,
                 abs_position_km: 1.0e-10,
                 abs_velocity_km_s: 1.0e-13
               ]}
  @defaults [
    method: :extended,
    sigma_points: [],
    covariance: nil,
    process_noise: nil,
    parameter_noise: %{},
    smoother: false,
    history: true,
    relinearize: {:deviation, 0.01, 1.0e-5},
    noise_step_s: 60.0
  ]

  def run(scenario, forces, measurements, opts \\ [])

  def run(%Scenario{maneuvers: []} = s, forces, measurements, opts)
      when is_list(forces) and is_list(measurements) do
    with true <-
           Keyword.keyword?(opts) and
             Keyword.keys(opts) -- (Problem.shared_keys() ++ Keyword.keys(@defaults)) == [],
         o = Map.new(Keyword.merge(@defaults, opts)),
         {:ok, o} <- method_options(o, opts),
         true <-
           is_boolean(o.smoother) and is_boolean(o.history) and
             (o.history or not o.smoother) and positive?(o.noise_step_s),
         {:ok, p} <-
           Problem.prepare_filter(
             s,
             forces,
             measurements,
             Keyword.take(opts, Problem.shared_keys())
             |> Keyword.put_new(:integrator, @integrator)
           ),
         {:ok, lower} <- Matrix.cholesky(o.covariance, length(p.x)),
         {:ok, noise} <- Noise.build(o.process_noise, o.parameter_noise, p.ids),
         {:ok, p} <-
           schedule(Map.merge(p, %{noise: noise, noise_step: o.noise_step_s, options: o})) do
      a = %{
        x: p.x,
        factor: Matrix.expand(lower),
        clones: [],
        nodes: [],
        records: [],
        counts: %{},
        sums: %{},
        t: 0.0,
        ref: p.x,
        force_descriptions: nil,
        window: nil,
        profile: %{}
      }

      with {:ok, a} <- loop(p, p.times, a), do: finish(p, a)
    else
      false -> {:error, :invalid_filter_options}
      e -> e
    end
  rescue
    ArithmeticError -> {:error, :numerical_overflow}
  end

  def run(%Scenario{maneuvers: [_ | _]}, _, _, _), do: {:error, :unsupported_filter_maneuvers}
  def run(_, _, _, _), do: {:error, :invalid_filter_options}

  defp method_options(%{method: :extended} = o, opts) do
    cond do
      Keyword.has_key?(opts, :sigma_points) -> {:error, :incompatible_filter_options}
      valid_policy?(o.relinearize) -> {:ok, Map.delete(o, :sigma_points)}
      true -> {:error, :invalid_filter_options}
    end
  end

  defp method_options(%{method: :unscented} = o, opts) do
    if Keyword.has_key?(opts, :relinearize) do
      {:error, :incompatible_filter_options}
    else
      with {:ok, sigma} <- Sigma.settings(o.sigma_points),
           do: {:ok, Map.put(Map.delete(o, :relinearize), :sigma_points, sigma)}
    end
  end

  defp method_options(_, _), do: {:error, :invalid_filter_options}
  defp positive?(v), do: Arguments.finite_number?(v) and v > 0
  defp valid_policy?(v) when v in [:never, :every_update], do: true
  defp valid_policy?({:deviation, r, v}), do: positive?(r) and positive?(v)
  defp valid_policy?(_), do: false

  defp schedule(p) do
    time = fn epoch -> 1.0 * Map.fetch!(p.epochs, epoch) end
    stop = fn o -> o.measurement.epochs |> Enum.map(time) |> Enum.max() end
    groups = Enum.group_by(p.obs, stop)

    lifetimes =
      for o <- p.obs,
          e <- o.measurement.epochs,
          o.measurement.enabled,
          time.(e) < stop.(o),
          reduce: %{} do
        m -> Map.update(m, e, stop.(o), &max(&1, stop.(o)))
      end

    if p.options.smoother and map_size(lifetimes) > 0 do
      {:error, :multi_epoch_smoothing_unsupported}
    else
      times = [0.0 | Enum.map(p.offsets, &(&1 * 1.0))] |> Enum.uniq() |> Enum.sort()

      {:ok,
       Map.merge(p, %{
         groups: groups,
         lifetimes: lifetimes,
         starts: Enum.group_by(Map.keys(lifetimes), time),
         times: times
       })}
    end
  end

  defp loop(_, [], a), do: {:ok, a}

  defp loop(p, [t | rest] = times, a) do
    epoch = Epoch.shift(p.scenario.initial_state.epoch, t)
    obs = Map.get(p.groups, t, [])

    with {:ok, a, f} <- predict(p, a, t, times),
         prior = if(p.options.smoother, do: {a.x, f}),
         {:ok, a} <- assimilate(p, a, obs, epoch) do
      n = length(p.x)

      factor = Enum.take(a.factor, n) |> Enum.map(&Enum.take(&1, n))

      node = %{
        epoch: epoch,
        kind: if(obs == [], do: :output, else: :measurement),
        filtered: Enum.take(a.x, n),
        covariance_factor: Matrix.pack(factor)
      }

      nodes = if p.options.history, do: [{node, prior} | a.nodes], else: [{node, nil}]
      a = manage_clones(p, %{a | nodes: nodes}, t)

      reset =
        case Map.get(p.options, :relinearize, :never) do
          :every_update ->
            obs != []

          :never ->
            false

          {:deviation, r, v} ->
            [dr, dv] = Matrix.sub(Enum.take(a.x, 6), Enum.take(a.ref, 6)) |> Enum.chunk_every(3)
            Matrix.dot(dr, dr) > r * r or Matrix.dot(dv, dv) > v * v
        end

      a =
        if reset do
          discarded = if p.profile and a.window != nil, do: a.window.remaining, else: 0
          charge(%{a | window: nil, ref: Enum.take(a.x, n)}, :discarded_nodes, discarded)
        else
          a
        end

      loop(p, rest, a)
    end
  end

  defp predict(_, %{t: t} = a, t, _), do: {:ok, a, nil}

  defp predict(%{options: %{method: :unscented}} = p, a, t, _) do
    start = a.t
    count = if p.noise, do: ceil((t - start) / p.noise_step), else: 1

    Enum.reduce_while(1..count, {:ok, a, nil}, fn i, {:ok, a, previous} ->
      stop = if i == count, do: t, else: start + (t - start) * i / count

      case sigma_step(p, a, stop) do
        {:ok, a, local} -> {:cont, {:ok, a, compose(previous, local)}}
        error -> {:halt, error}
      end
    end)
  end

  defp predict(p, a, t, times) do
    with {:ok, w, a} <- window(p, a, times),
         {timing, {:ok, f, q, old, new, noise_us, w}} <-
           timed(p, fn -> Arc.transition(p, w, t) end) do
      n = length(p.x)
      x = Matrix.plus(new, Matrix.mv(f, Matrix.sub(Enum.take(a.x, n), old))) ++ Enum.drop(a.x, n)

      aug =
        if a.clones == [],
          do: f,
          else:
            Enum.map(f, &(&1 ++ Matrix.zeros(length(a.x) - n))) ++
              Enum.drop(Matrix.identity(length(a.x)), n)

      propagated = Matrix.multiply(aug, a.factor)

      added =
        if q,
          do: q ++ List.duplicate(Matrix.zeros(length(hd(q))), length(x) - n),
          else: List.duplicate([], length(x))

      {factor, smoothing} = prediction_factor(p, a.factor, propagated, added)

      {:ok,
       %{a | x: x, factor: factor, ref: new, t: t, window: w}
       |> charge(:transition_us, timing - noise_us)
       |> charge(:noise_us, noise_us), smoothing}
    else
      {_, {:error, _} = e} -> e
      e -> e
    end
  end

  # If x0 | x1 and x1 | x2 have independent conditional errors, the
  # composed error columns are [S01 | G01 S12] and G02 = G01 G12.
  defp compose(nil, local), do: local

  defp compose({lower, cross, conditional}, {next, local_cross, local_conditional}) do
    gain_cross = Matrix.multiply(cross, Matrix.whiten(lower, local_cross))
    mapped = Matrix.multiply(cross, Matrix.whiten(lower, local_conditional))
    {next, gain_cross, SquareRoot.lower_factor(Matrix.join(conditional, mapped))}
  end

  defp sigma_step(p, a, t) do
    {us, prediction} = timed(p, fn -> SigmaArc.predict(p, a, t) end)

    with {:ok, x, projected, added, descriptions} <- prediction do
      {qr_us, {factor, smoothing}} =
        timed(p, fn -> prediction_factor(p, a.factor, projected, added) end)

      {:ok,
       %{
         a
         | x: x,
           factor: factor,
           ref: x,
           t: t,
           force_descriptions: a.force_descriptions || descriptions
       }
       |> charge(:sigma_propagation_us, us)
       |> charge(:prediction_factor_us, qr_us), smoothing}
    end
  end

  defp prediction_factor(p, prior, propagated, added) do
    n = length(prior)
    top = Matrix.join(propagated, added)

    if p.options.smoother do
      # Joint square root of [prediction, previous filtered state]. The
      # lower-right block is the conditional factor for the RTS recursion.
      bottom = Enum.map(prior, &(&1 ++ Matrix.zeros(length(hd(added)))))
      {top_rows, rest} = SquareRoot.lower_factor(top ++ bottom) |> Enum.split(n)
      factor = Enum.map(top_rows, &Enum.take(&1, n))
      {cross, conditional} = Enum.map(rest, &Enum.split(&1, n)) |> Enum.unzip()
      {factor, {Matrix.pack(factor), cross, conditional}}
    else
      {SquareRoot.lower_factor(top), nil}
    end
  end

  defp window(p, a, [t | _] = times) do
    if a.window && Map.has_key?(a.window.intervals, t) do
      {:ok, a.window, a}
    else
      ref =
        if match?({:deviation, _, _}, p.options.relinearize),
          do: Enum.take(a.x, length(p.x)),
          else: a.ref

      batch = Enum.take(times, 64)

      batch =
        if p.options.relinearize == :every_update do
          {outputs, observed} = Enum.split_while(batch, &(not Map.has_key?(p.groups, &1)))
          outputs ++ Enum.take(observed, 1)
        else
          batch
        end

      {us, result} = timed(p, fn -> Arc.window(p, a.t, ref, batch) end)

      with {:ok, w} <- result,
           do:
             {:ok, w,
              charge(
                %{a | force_descriptions: a.force_descriptions || w.force_descriptions},
                :propagation_us,
                us
              )}
    end
  end

  defp assimilate(p, a, obs, e) do
    Enum.reduce_while(obs, {:ok, a}, fn o, {:ok, a} ->
      {us, result} = timed(p, fn -> Observation.apply(o, p, a, e) end)

      case result do
        {:ok, a, rec} ->
          records = if p.options.history, do: [rec | a.records], else: []

          a = %{
            a
            | records: records,
              counts: Map.update(a.counts, rec.status, 1, &(&1 + 1)),
              sums: Result.accumulate(rec, a.sums)
          }

          {:cont, {:ok, charge(a, :observation_us, us)}}

        err ->
          {:halt, err}
      end
    end)
  end

  defp manage_clones(%{lifetimes: lives}, a, _) when map_size(lives) == 0, do: a

  defp manage_clones(p, a, t) do
    keep = Enum.filter(a.clones, &(p.lifetimes[&1] > t))
    new = Map.get(p.starts, t, [])

    if keep == a.clones and new == [] do
      a
    else
      n = length(p.x)

      indices =
        Enum.to_list(0..(n - 1)) ++
          Enum.flat_map(keep, fn e ->
            start = n + 6 * Enum.find_index(a.clones, &(&1 == e))
            Enum.to_list(start..(start + 5))
          end)

      pick = fn v -> Enum.map(indices, &Enum.at(v, &1)) end
      add_clones = fn rows -> rows ++ Enum.flat_map(new, fn _ -> Enum.take(rows, 6) end) end
      retained = pick.(a.factor)

      # Expired clone columns would change the spread of every future sigma
      # point. Marginalize before copying rows for newly opened intervals.
      factor =
        if keep != a.clones and p.options.method == :unscented do
          SquareRoot.lower_factor(retained)
        else
          retained
        end

      %{
        a
        | x: add_clones.(pick.(a.x)),
          factor: add_clones.(factor),
          clones: keep ++ new
      }
    end
  end

  defp finish(p, a) do
    {us, result} = timed(p, fn -> smooth(a.nodes, p.options.smoother) end)

    with {:ok, nodes} <- result do
      records = Enum.reverse(a.records)

      records =
        if p.options.smoother do
          by_epoch = Map.new(nodes, fn n -> {n.epoch.seconds_since_j2000, n.smoothed} end)
          by_index = Map.new(p.obs, &{&1.index, &1})

          Enum.map(records, fn rec ->
            if rec.status in [:accepted, :edited] do
              o = by_index[rec.index]
              [e | _] = o.measurement.epochs
              x = by_epoch[1.0 * e.seconds_since_j2000] || by_epoch[e.seconds_since_j2000]
              %{rec | smoothed: Observation.residual(o, p, %{x: x, clones: []}, e)}
            else
              rec
            end
          end)
        else
          records
        end

      last = List.last(nodes)
      {s, params} = Problem.scenario(p, last.filtered)

      {:ok,
       %FilterResult{
         method: p.options.method,
         configuration: Problem.configuration(p, a.force_descriptions || []),
         state: %{s.initial_state | epoch: last.epoch},
         covariance: FilterResult.covariance(last),
         covariance_factor: last.covariance_factor,
         parameters: params,
         parameter_order: p.ids,
         nodes: nodes,
         residuals: records,
         counts: a.counts,
         statistics: Result.summarize(a.sums),
         profile: if(p.profile, do: Map.put(a.profile, :smoother_us, us))
       }}
    end
  end

  defp smooth(nodes, false), do: {:ok, Enum.reverse(Enum.map(nodes, &elem(&1, 0)))}

  defp smooth([{last, prior} | rest], true) do
    last =
      Map.merge(last, %{
        smoothed: last.filtered,
        smoothed_factor: last.covariance_factor
      })

    {nodes, _} =
      Enum.reduce(rest, {[last], prior}, fn {node, pred},
                                            {[next | _] = out, {xp, {lower, cross, conditional}}} ->
        correction = Matrix.forward(lower, Matrix.sub(next.smoothed, xp))
        x = Matrix.plus(node.filtered, Matrix.mv(cross, correction))

        mapped =
          Matrix.multiply(cross, Matrix.whiten(lower, Matrix.expand(next.smoothed_factor)))

        factor = SquareRoot.lower_factor(Matrix.join(conditional, mapped))

        node =
          Map.merge(node, %{
            smoothed: x,
            smoothed_factor: Matrix.pack(factor)
          })

        {[node | out], pred}
      end)

    {:ok, nodes}
  end

  defp timed(%{profile: true}, fun), do: :timer.tc(fun)
  defp timed(_, fun), do: {0, fun.()}
  defp charge(a, _, 0), do: a
  defp charge(a, key, us), do: %{a | profile: Map.update(a.profile, key, us, &(&1 + us))}
end
