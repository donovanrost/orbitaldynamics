defmodule Orbital.Conjunction.ValidationRecords do
  @moduledoc "Verification of the circular Gaussian encounter-plane integral."
  @behaviour Orbital.Assurance.ModelValidation.Provider
  @impl true
  def records do
    [
      %{
        "id" => "conjunction.collision_probability_2d",
        "model" => "short_encounter_circular_gaussian_probability",
        "implementation" => "foster_alfano_circle",
        "validation_level" => "validated",
        "covered_regime" =>
          "Independent Gaussian position errors at closest approach, circular combined hard-body region.",
        "tolerances" => %{"cara_relative_probability" => 1.0e-6},
        "evidence" => [
          "NASA CARA PcTestCaseCDMs, Pc2D, 2026.12",
          "Alfano 2009 TCA states and CARA reference probabilities"
        ],
        "known_limits" => [
          "Rectilinear relative motion and constant covariance. Encounter curvature and covariance evolution are not assessed."
        ]
      }
    ]
  end
end
