defmodule Orbital.Events.WindowMargins.Validity do
  @moduledoc false
  alias Orbital.Events.{SampledBoundary, WindowMargins.Profile}
  alias Orbital.Astro.Propagators.Numerical.DenseEphemeris
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.Vector3, as: V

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
               direction(ctx.arc, projection, settings.k / peak.sigma),
             {:ok, eta, _method} <- estimate(ctx, peak, dx, {a, b}, step, projection.sample) do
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
  defp direction(arc, projection, scale) do
    weights = Enum.map(projection.weights, &(&1 * scale))

    if arc.noise == nil do
      {:ok, Matrix.mv(arc.seed.factor, weights)}
    else
      n = length(weights)
      {_, flat} = projection.sample
      psi = Enum.chunk_every(flat, n) ++ Enum.drop(Matrix.identity(n), 6)

      with {:ok, [dx]} <-
             Matrix.right_solve([Matrix.mv(projection.factor, weights)], Matrix.transpose(psi)),
           do: {:ok, dx}
    end
  end

  # Fit both signs to the same three transported probes. Using the actual
  # scalar at each epoch includes motion of the Sun, site or pointing law.
  def estimate(ctx, peak, dx, {a, b} = bounds, step, sample \\ nil) do
    t = peak.epoch_s
    e = ctx.arc.trajectory.assumptions.dense_ephemeris
    bracket = Enum.find(ctx.peaks, fn {l, r, _, _} -> l < t and t < r end)

    with {l, r, _, _} <- bracket,
         h = min(0.25, min(t - max(l, a), min(r, b) - t) / 2),
         true <- h > max(1.0e-4, abs(t) * 1.0e-12),
         true <- map_size(e.jumps) == 0 and map_size(e.switch_limits) == 0,
         {:ok, {s, dr} = center} <-
           if(sample, do: displacement(sample, dx), else: transport(e, t, dx)),
         true <- V.norm(dr) <= 0.01 * V.norm(s.position_km),
         {:ok, left} <- transport(e, t - h, dx),
         {:ok, right} <- transport(e, t + h, dx),
         {:ok, errors} <-
           SampledBoundary.map([-1, 1], fn sign ->
             with {:ok, y} <- value(ctx, center, sign),
                  {:ok, u} <- value(ctx, left, sign),
                  {:ok, v} <- value(ctx, right, sign),
                  curvature = y - u + (y - v),
                  true <- curvature > 1.0e-14 * max(1, abs(y)),
                  offset = (v - u) / (2 * curvature),
                  true <- abs(offset) <= 0.5,
                  gain = 0.5 * curvature * offset * offset,
                  {:ok, trial} <- transport(e, t + h * offset, dx),
                  {:ok, actual} <- value(ctx, trial, sign),
                  true <- actual >= y and abs(actual - y - gain) <= 1.0e-7 * step do
               {:ok, abs(actual - peak.margin - sign * step) / step}
             end
           end),
         eta = Enum.max(errors),
         true <- abs(eta - ctx.validity.max_nonlinearity) > 1.0e-6 do
      {:ok, eta, :local}
    else
      _ -> search(ctx, peak, dx, bounds, step)
    end
  end

  def search(ctx, peak, dx, {a, b}, step) do
    e = ctx.arc.trajectory.assumptions.dense_ephemeris

    with {:ok, errors} <-
           SampledBoundary.map([-1, 1], fn sign ->
             f = fn t ->
               with {:ok, sample} <- transport(e, t, dx), do: value(ctx, sample, sign)
             end

             with {:ok, {_, v}} <- Profile.maximum(f, a, b),
                  do: {:ok, abs(v - peak.margin - sign * step) / step}
           end),
         do: {:ok, Enum.max(errors), :search}
  end

  defp transport(e, t, dx) do
    with {:ok, sample} <- DenseEphemeris.state_and_stm_at(e, t), do: displacement(sample, dx)
  end

  defp displacement({s, flat}, dx) do
    n = length(dx)
    dr = flat |> Enum.take(3 * n) |> Enum.chunk_every(n) |> Matrix.mv(dx)
    {:ok, {s, List.to_tuple(dr)}}
  end

  defp value(ctx, {s, dr}, sign) do
    ctx.g.(%{s | position_km: V.add(s.position_km, V.scale(dr, sign))})
  end
end
