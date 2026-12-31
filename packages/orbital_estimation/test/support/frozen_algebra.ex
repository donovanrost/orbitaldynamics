defmodule Orbital.Estimation.Filter.FrozenAlgebra do
  @moduledoc false
  alias Orbital.Foundation.Matrix, as: M

  import Orbital.Foundation.Matrix, only: [join: 2, expand: 1, zeros: 1, covariance: 1, pack: 1]

  def update(x, factor, h, residual, lower_r, threshold) do
    update_projected(x, factor, M.multiply(h, factor), residual, expand(lower_r), threshold)
  end

  def update_projected(x, factor, projected, residual, noise, threshold) do
    m = length(residual)
    observed = join(noise, projected)
    padding = zeros(length(hd(noise)))
    state = Enum.map(factor, &(padding ++ &1))

    {innovation, conditional} =
      Orbital.Foundation.SquareRoot.lower_factor(observed ++ state) |> Enum.split(m)

    innovation = Enum.map(innovation, &Enum.take(&1, m))
    compact = pack(innovation)
    white = M.forward(compact, residual)
    nis = M.dot(white, white)
    covariance = covariance(innovation)

    if threshold != nil and nis > threshold do
      {:ok, x, factor, :edited, covariance, compact, nis}
    else
      {cross, posterior} = Enum.map(conditional, &Enum.split(&1, m)) |> Enum.unzip()
      {:ok, M.plus(x, M.mv(cross, white)), posterior, :accepted, covariance, compact, nis}
    end
  end

  # Original Observation reporting steps, applied after the model-axis update.
  def raw(transform, residual, compact) do
    factor =
      M.multiply(transform, M.expand(compact))
      |> Orbital.Foundation.SquareRoot.lower_factor()

    covariance = M.covariance(factor)
    lower = M.pack(factor)
    raw = M.mv(transform, residual)
    {raw, {covariance, lower, M.forward(lower, raw)}}
  end
end
