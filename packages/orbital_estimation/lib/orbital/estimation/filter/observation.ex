defmodule Orbital.Estimation.Filter.Observation do
  @moduledoc false
  alias Orbital.Estimation.Result
  alias Orbital.Foundation.Matrix
  alias Orbital.Estimation.Filter.Algebra

  def apply(o, p, a, epoch) do
    m = o.measurement
    rec = Map.merge(Result.record(o), %{innovation_covariance: nil, postfit: nil, smoothed: nil})
    evaluation = if m.enabled, do: evaluate(o, p, a, epoch), else: :disabled

    case evaluation do
      :disabled ->
        {:ok, a, Map.put(rec, :status, :disabled)}

      {:invalid, why} ->
        {:ok, a, Map.merge(rec, %{status: :invalid, reason: why})}

      {:ok, r, e} ->
        threshold = if p.editing, do: Map.fetch!(p.thresholds, length(r))

        with {:ok, h} <- design(o, p, a, epoch, e),
             {us, {:ok, x, factor_post, status, s, factor, nis}} <-
               timed_update(p.profile, fn ->
                 Algebra.update(a.x, a.factor, h, r, o.lower, threshold)
               end),
             {raw_s, l} = raw_innovation(m, s, factor) do
          raw = raw(m, r)

          profile =
            if p.profile,
              do: Map.update(a.profile, :factor_update_us, us, &(&1 + us)),
              else: a.profile

          a = %{a | x: x, factor: factor_post, profile: profile}

          rec =
            Map.merge(rec, %{
              status: status,
              raw: raw,
              whitened: Matrix.forward(l, raw),
              mahalanobis_squared: nis,
              innovation_covariance: raw_s,
              postfit: residual(o, p, a, epoch)
            })

          {:ok, a, rec}
        else
          {_, {:error, why}} -> {:error, {:measurement, o.index, why}}
          {:error, why} -> {:error, {:measurement, o.index, why}}
        end

      {:error, why} ->
        {:error, {:measurement, o.index, why}}
    end
  end

  defp timed_update(true, fun), do: :timer.tc(fun)
  defp timed_update(false, fun), do: {0, fun.()}

  def residual(o, p, a, epoch) do
    case evaluate(o, p, a, epoch) do
      {:ok, r, _} -> raw(o.measurement, r)
      _ -> nil
    end
  end

  defp raw_innovation(%{raw_transform: nil}, s, l), do: {s, l}

  defp raw_innovation(m, _, l) do
    factor =
      Matrix.multiply(m.raw_transform, Matrix.expand(l))
      |> Orbital.Foundation.SquareRoot.lower_factor()

    {Matrix.covariance(factor), Matrix.pack(factor)}
  end

  defp raw(%{raw_transform: nil}, r), do: r
  defp raw(m, r), do: Matrix.mv(m.raw_transform, r)

  defp evaluate(o, p, a, epoch) do
    m = o.measurement

    states =
      Map.new(m.epochs, fn t ->
        offset = offset(a, t, epoch, p)
        [rx, ry, rz, vx, vy, vz] = Enum.slice(a.x, offset, 6)

        {t,
         %{
           p.scenario.initial_state
           | epoch: t,
             position_km: {rx, ry, rz},
             velocity_km_s: {vx, vy, vz}
         }}
      end)

    params = Map.new(Enum.zip(p.ids, Enum.drop(a.x, 6)))

    with {:ok, e} <- o.model.evaluate(m, states, params),
         n = length(m.observed),
         true <- is_map(e) and Matrix.vector?(Map.get(e, :predicted), n),
         r = Map.get_lazy(e, :residual, fn -> Matrix.sub(m.observed, e.predicted) end),
         true <- Matrix.vector?(r, n) do
      {:ok, r, e}
    else
      false -> {:error, :invalid_prediction}
      e -> e
    end
  end

  defp offset(_, t, e, _) when t == e, do: 0
  defp offset(a, t, _, p), do: length(p.x) + 6 * Enum.find_index(a.clones, &(&1 == t))

  defp design(o, p, a, epoch, e) do
    n = length(o.measurement.observed)
    blocks = Map.get(e, :state_partials)
    direct = Map.get(e, :parameter_partials, %{})

    with true <- is_list(blocks) and is_map(direct),
         true <-
           Enum.all?(blocks, fn
             {t, h} -> t in o.measurement.epochs and Matrix.shape?(h, n, 6)
             _ -> false
           end),
         true <-
           Enum.all?(direct, fn {k, v} ->
             Map.has_key?(o.measurement.parameters, k) and Matrix.vector?(v, n)
           end) do
      zero = Matrix.zeros(n)

      cols =
        List.duplicate(zero, 6) ++
          Enum.map(p.ids, &Map.get(direct, &1, zero)) ++
          List.duplicate(zero, 6 * length(a.clones))

      h =
        Enum.reduce(blocks, cols, fn {t, b}, acc ->
          idx = offset(a, t, epoch, p)
          {pre, rest} = Enum.split(acc, idx)
          {old, tail} = Enum.split(rest, 6)
          pre ++ Enum.zip_with(old, Matrix.transpose(b), &Matrix.plus/2) ++ tail
        end)

      {:ok, Matrix.transpose(h)}
    else
      _ -> {:error, :invalid_partials}
    end
  end
end
