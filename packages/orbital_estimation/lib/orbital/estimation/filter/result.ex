defmodule Orbital.Estimation.Filter.Result do
  @moduledoc "Sequential Cartesian estimates, joint physical covariances, and observation innovations."
  defstruct [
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
end
