defmodule Orbital.Estimation.Filter.Result do
  @moduledoc """
  Sequential Cartesian estimates, packed joint covariance factors, and innovations.

  Residual records share keys with the batch estimator. Here `whitened` uses the
  prefit innovation covariance S = H P Hᵀ + R and `mahalanobis_squared` is NIS.
  Sequential `whitened_rms` summarizes these innovations. The batch estimator
  whitens its residuals with measurement covariance R.
  """

  defstruct [
    :method,
    :configuration,
    :state,
    :parameters,
    :parameter_order,
    :covariance,
    :covariance_factor,
    :nodes,
    :residuals,
    :counts,
    :statistics,
    :profile
  ]

  @doc """
  Expands the filtered or smoothed covariance for a node, or the final node of
  a result. Returns nil for a smoothed covariance when smoothing was disabled.
  Use the packed factor directly for projections in ill-conditioned cases.
  """
  def covariance(estimate, kind \\ :filtered)
  def covariance(%__MODULE__{covariance: p}, :filtered), do: p

  def covariance(%__MODULE__{nodes: nodes}, :smoothed),
    do: covariance(List.last(nodes), :smoothed)

  def covariance(%{covariance_factor: l}, :filtered), do: expand(l)
  def covariance(%{smoothed_factor: l}, :smoothed), do: expand(l)
  def covariance(%{covariance_factor: _}, :smoothed), do: nil
  defp expand(l), do: Orbital.Foundation.Matrix.covariance(Orbital.Foundation.Matrix.expand(l))
end
