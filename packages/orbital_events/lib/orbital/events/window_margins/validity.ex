defmodule Orbital.Events.WindowMargins.Validity do
  @moduledoc false
  alias Orbital.Events.{SampledBoundary, WindowMargins.Profile}
  alias Orbital.Astro.Propagators.Numerical.DenseEphemeris
  alias Orbital.Foundation.Matrix

  def check(%{validity: false}, _, _, _, _),
    do: %{linear_gaussian: :undetermined, reason: :disabled}

  def check(ctx, peak, projection, {a, b}, reason) do
    settings = ctx.validity

    record =
      Map.merge(settings, %{
        linear_gaussian: :undetermined,
        linear_covariance_propagation_assumed: true,
        noise_frozen: ctx.arc.noise != nil
      })

    cond do
      reason ->
        Map.put(record, :reason, reason)

      peak.sigma == 0 ->
        Map.put(record, :reason, :zero_sigma)

      peak.epoch_s == a or peak.epoch_s == b ->
        Map.put(record, :reason, :clipped_peak)

      true ->
        step = settings.k * peak.sigma

        with {:ok, dx} <-
               direction(ctx.arc, peak.epoch_s, projection, settings.k / peak.sigma),
             {:ok, errors} <-
               SampledBoundary.map([-1, 1], fn sign ->
                 f = fn t -> perturbed(ctx, t, dx, sign) end

                 with {:ok, {_, v}} <- Profile.maximum(f, a, b),
                      do: {:ok, abs(v - peak.margin - sign * step) / step}
               end) do
          eta = Enum.max(errors)

          Map.merge(record, %{
            eta: eta,
            linear_gaussian: if(eta <= settings.max_nonlinearity, do: :valid, else: :nonlinear)
          })
        else
          {:error, r} -> Map.put(record, :reason, r)
          {:unknown, r} -> Map.put(record, :reason, r)
        end
    end
  end

  # Without noise, propagated factors still use seed columns. With noise,
  # solve once for the equivalent seed displacement in augmented coordinates.
  defp direction(arc, t, {cov, grad}, scale) do
    weights =
      Matrix.mv(Matrix.transpose(Enum.take(cov.factor, 3)), Tuple.to_list(grad))
      |> Enum.map(&(&1 * scale))

    if arc.noise == nil do
      {:ok, Matrix.mv(arc.seed.factor, weights)}
    else
      n = length(weights)

      with {:ok, flat} <- DenseEphemeris.stm_at(arc.trajectory.assumptions.dense_ephemeris, t),
           psi = Enum.chunk_every(flat, n) ++ Enum.drop(Matrix.identity(n), 6),
           {:ok, [dx]} <-
             Matrix.right_solve([Matrix.mv(cov.factor, weights)], Matrix.transpose(psi)),
           do: {:ok, dx}
    end
  end

  defp perturbed(ctx, t, dx, sign) do
    with {:ok, s} <- ctx.source.sampler.(t),
         {:ok, flat} <- DenseEphemeris.stm_at(ctx.arc.trajectory.assumptions.dense_ephemeris, t) do
      n = length(dx)
      dr = flat |> Enum.take(3 * n) |> Enum.chunk_every(n) |> Matrix.mv(dx)
      pos = Enum.zip_with(Tuple.to_list(s.position_km), dr, &(&1 + sign * &2)) |> List.to_tuple()
      ctx.g.(%{s | position_km: pos})
    end
  end
end
