defmodule Orbital.Conjunction.ValidationRecords do
  @moduledoc "Verification of the circular Gaussian encounter-plane integral."
  @behaviour Orbital.Assurance.ModelValidation.Provider
  @impl true
  def records do
    [
      %{
        "id" => "conjunction.collision_probability_2d",
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.cara@sha256:e72862f19fbd0b32e01ea1fd836a4d812db7b0df3a330fd13c8df05b84ecf794",
            "version" => "1"
          }
        ],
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
        "id" => "conjunction.pc3d",
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.cara@sha256:e72862f19fbd0b32e01ea1fd836a4d812db7b0df3a330fd13c8df05b84ecf794",
            "version" => "1"
          }
        ],
        "model" => "expected_collision_count",
        "implementation" => "hall_3d_nc",
        "validation_level" => "validated",
        "covered_regime" =>
          "Two-body motion with independent equinoctial Gaussian errors at TCA and a spherical hard body.",
        "tolerances" => %{"relative_count" => 0.001},
        "evidence" => ["CARA workbook Nc3D and Alfano 2009 Pc3D with published encounter windows"],
        "known_limits" => [
          "Expected entries approximate probability for an isolated encounter. Blended encounters, edge peaks and unresolved quadrature require review."
        ]
      },
      %{
        "id" => "conjunction.max_probability_scaling",
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.cara@sha256:e72862f19fbd0b32e01ea1fd836a4d812db7b0df3a330fd13c8df05b84ecf794",
            "version" => "1"
          },
          %{
            "ref" =>
              "truth.probability@sha256:c585b4f936177a1858fa0e58d8ddfe3a2251bbf4f09bbbfd7e32c127e095b501",
            "version" => "1"
          }
        ],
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
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.cara@sha256:e72862f19fbd0b32e01ea1fd836a4d812db7b0df3a330fd13c8df05b84ecf794",
            "version" => "1"
          }
        ],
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
