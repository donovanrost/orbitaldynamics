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
          "The nominal integral assumes rectilinear relative motion and constant covariance."
        ]
      },
      %{
        "id" => "conjunction.max_probability_scaling",
        "model" => "common_covariance_scale",
        "implementation" => "finite_disc_maximum",
        "validation_level" => "validated",
        "covered_regime" =>
          "Positive definite nominal encounter-plane covariance, fixed shape, circular radius.",
        "tolerances" => %{"cara_relative_maximum" => 0.005},
        "evidence" => [
          "NASA CARA DilutionMaxPc unit cases and independent high precision finite-disc extrema"
        ],
        "known_limits" => [
          "The maximum is conditional on common scaling of the nominal covariance."
        ]
      },
      %{
        "id" => "conjunction.pc2d_offset_variation",
        "model" => "two_body_offset_from_tca",
        "implementation" => "hall_2019_offset_variation",
        "validation_level" => "validated",
        "covered_regime" =>
          "Independent Cartesian two-body state errors over the symmetric Coppola validity interval.",
        "tolerances" => %{"absolute_variation" => 0.001},
        "evidence" => [
          "Independent dense Cartesian propagation and disc integration on CARA conjunctions"
        ],
        "known_limits" => [
          "Finite sampling and unremediated state covariances. Hall’s central 95% calibration interval spans half-widths 0.17–9.8 s. For slow Alfano case 2, V = 0.036 misses an approximately 2.5-fold underestimate."
        ]
      }
    ]
  end
end
