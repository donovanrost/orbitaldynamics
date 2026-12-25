defmodule Orbital.PropagatorsNx.NxValidationRecords do
  @moduledoc """
  Model-validation record for the Nx-backed propagators.

  Registered through the `:model_validation_providers` application environment key.
  """

  @behaviour Orbital.Assurance.ModelValidation.Provider

  @records %{
    "propagator.two_body_nx" => %{
      "id" => "propagator.two_body_nx",
      "datasets" => [],
      "model" => "point_mass_two_body",
      "implementation" => "two_body_nx",
      "validation_level" => "educational",
      "covered_regime" => "homogeneous small-batch LEO comparison cases",
      "tolerances" => %{"position_km" => 1.0e-5, "velocity_km_s" => 1.0e-8},
      "evidence" => ["backend comparison tests against scalar two-body propagation"],
      "known_limits" => ["experimental accelerator path", "not a default performance win"]
    }
  }

  @impl true
  def records, do: Map.values(@records)
end
