defmodule Orbital.Conjunction.ValidationRecords do
  @moduledoc "Verification of the circular Gaussian encounter-plane integral."
  @behaviour Orbital.Assurance.ModelValidation.Provider
  @cara %{
    "ref" =>
      "standard_suite.cara@sha256:aee73e6ff84fc6ba729203131eadea39c91011570fe57377ed0e2435c8ccbd70",
    "version" => "1"
  }
  @truth %{
    "ref" =>
      "truth.probability@sha256:c585b4f936177a1858fa0e58d8ddfe3a2251bbf4f09bbbfd7e32c127e095b501",
    "version" => "1"
  }
  @pc "conjunction.collision_probability_2d"
  @impl true
  def records do
    [
      sweep(),
      duration(),
      %{
        "id" => "conjunction.collision_probability_2d",
        "datasets" => [
          @cara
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
          @cara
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
          @cara,
          @truth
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
          @cara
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

  defp scope(id, parameters, limits) do
    %{
      "regions" => [
        %{
          "id" => id,
          "parameters" => parameters,
          "tolerances" => limits,
          "evidence" => [%{"source" => id, "case" => id}]
        }
      ]
    }
  end

  defp sweep do
    params = %{
      "omitron_km" => [0.02],
      "sweep_km" => [0.0, 0.01, 0.1, 1.0, 3.0, 10.0, 30.0],
      "npd_km" => 52.84 / 1000
    }

    limits = %{
      "pc.*.relative" => 2.0e-8,
      "zero_radius" => "exact",
      "combined_npd" => "exact",
      "remediated" => "exact",
      "remediated_probability" => "exact"
    }

    %{
      "id" => @pc <> ".pc_circle_sweep",
      "refines" => @pc,
      "datasets" => [@cara, @truth],
      "implementation" => "foster_alfano_circle",
      "model" => "short_encounter_circular_gaussian_probability",
      "validation_level" => "validated",
      "covered_regime" => "Omitron 1, seven PcCircle radii and Test07 covariance remediation.",
      "evidence" => [
        "Independent 65-digit disc integral and exact outcomes at zero radius and after remediation."
      ],
      "known_limits" => [
        "Thin covariance makes the published PcCircle spread sensitive to quadrature. Only the independent integral grades nonzero probabilities."
      ],
      "tolerances" => %{"relative_integral" => 2.0e-8},
      "scope" => scope("cara.pc_circle_sweep", params, limits)
    }
  end

  defp duration do
    params = %{
      "gamma" => 1.0e-16,
      "endpoint_radii_km" => [0.02, 52.84 / 1000],
      "variation_cases" => 84,
      "defined_widths" => 82
    }

    limits = %{
      "duration.*.start_relative" => 5.0e-8,
      "duration.*.end_relative" => 5.0e-8,
      "window.*.relative" => 4.0e-10,
      "window.*.undefined" => "exact"
    }

    %{
      "id" => "conjunction.encounter_duration",
      "datasets" => [@cara],
      "model" => "linear_encounter_interval",
      "implementation" => "coppola_2012_gamma_1e-16",
      "validation_level" => "validated",
      "covered_regime" => "Two LinearConjDuration vectors and all 84 offset variation cases.",
      "evidence" => [
        "CARA endpoints and independent max(abs(start), abs(end), end − start) windows."
      ],
      "known_limits" => [
        "Rectilinear motion and constant covariance at γ = 1e−16. Asymmetric radius terms follow AAS 12-248, equations 15–16."
      ],
      "tolerances" => %{"relative_endpoint" => 5.0e-8, "relative_window" => 4.0e-10},
      "scope" => scope("cara.linear_conj_duration", params, limits)
    }
  end
end
