defmodule Orbital.Astro.Propagators.ValidationRecords do
  @moduledoc """
  Model-validation records for the scalar propagators and the drag force model.

  Registered through the `:model_validation_providers` application environment key.
  """

  @behaviour Orbital.Assurance.ModelValidation.Provider

  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.{J2Drag, TwoBodyDrag}
  alias Orbital.Astro.Propagators.Registry, as: PropagatorRegistry

  @records %{
    "integrator.variational" => %{
      "id" => "integrator.variational",
      "datasets" => [
        %{
          "ref" =>
            "truth.orekit.j2_drag_stm@sha256:adc8eff354b6eae7f3679909451831df5d75bc0b1b35faba01fd3b6cbc76e848",
          "version" => "1"
        }
      ],
      "model" => "cartesian_variational_equations",
      "implementation" => "numerical_variational",
      "validation_level" => "analysis",
      "covered_regime" =>
        "Cartesian linear perturbations over eight fixed-step Earth J2 and exponential drag arcs.",
      "tolerances" => %{"position_component_m" => 1.0e-8, "velocity_component_m_s" => 1.0e-11},
      "evidence" => [
        "Orekit Jacobian responses to 1 m, 1 mm/s and 0.01 Cd perturbations: peak component errors 8.49e-11 m and 9.14e-14 m/s"
      ],
      "known_limits" => ["Sensitivity at fixed epochs on the state-controlled mesh"]
    },
    "integrator.dop853" => %{
      "id" => "integrator.dop853",
      "datasets" => [
        %{
          "ref" =>
            "truth.orekit.itrf_eop_mission_baseline@sha256:224ef648d622c17f693d6f2e1b899ff248a80b7d859fb1682ab3397185d5d746",
          "version" => "1"
        }
      ],
      "model" => "dormand_prince_853_cartesian",
      "implementation" => "dop853",
      "validation_level" => "analysis",
      "covered_regime" =>
        "Two-hour Earth J2 propagation compared at 25 EME2000 epochs with matched Orekit tolerances.",
      "tolerances" => %{"position_norm_m" => 0.001, "velocity_norm_m_s" => 1.0e-6},
      "evidence" => [
        "Independent Orekit Cartesian J2 trajectory comparison",
        "Kepler and manufactured-solution convergence tests"
      ],
      "known_limits" => [
        "Primary Cartesian state only",
        "Local tolerances do not bound long-arc global error"
      ]
    },
    "force_model.atmospheric_drag" => %{
      "id" => "force_model.atmospheric_drag",
      "datasets" => [],
      "model" => "co_rotating_reference_atmosphere_drag",
      "implementation" => "atmospheric_drag",
      "validation_level" => "educational",
      "covered_regime" =>
        "single-state Earth/J2000 LEO drag acceleration with constant co-rotation and a validated atmosphere-density provider",
      "tolerances" => %{
        "density_kg_m3" => 1.0e-18,
        "atmosphere_velocity_km_s" => 1.0e-12,
        "relative_velocity_km_s" => 1.0e-12,
        "relative_speed_km_s" => 1.0e-12,
        "acceleration_km_s2" => 1.0e-15,
        "acceleration_magnitude_km_s2" => 1.0e-15
      },
      "evidence" => [
        "unit tests check atmosphere-relative direction, SI conversion, provider identity, and invalid-input boundaries",
        "curated 400 km reference fixture is evaluated through the atmospheric_drag force model acceleration"
      ],
      "known_limits" => AtmosphericDrag.model_limits()
    },
    "propagator.two_body_drag" => %{
      "id" => "propagator.two_body_drag",
      "datasets" => [],
      "model" => "fixed_step_point_mass_with_co_rotating_reference_atmosphere_drag",
      "implementation" => "two_body_drag",
      "validation_level" => "educational",
      "covered_regime" =>
        "Earth/J2000 LEO fixed-step RK4 with point-mass gravity, explicit spacecraft ballistic properties, and a validated atmosphere-density provider",
      "tolerances" => %{
        "final_position_km" => 1.0e-8,
        "final_velocity_km_s" => 1.0e-11,
        "final_specific_energy_km2_s2" => 1.0e-10,
        "specific_energy_change_km2_s2" => 1.0e-10
      },
      "evidence" => [
        "zero-density provider parameters recover scalar fixed-step two-body states exactly",
        "curated 600 second LEO fixture is evaluated through the public programmatic Study path"
      ],
      "known_limits" => TwoBodyDrag.model_limits()
    },
    "propagator.j2_drag" => %{
      "id" => "propagator.j2_drag",
      "datasets" => [
        %{
          "ref" =>
            "truth.orekit.j2_drag_envelope@sha256:7f5d12fdd769a8fb16d672462762e0c9dc38b6b28417dc3460b7ac09fe628861",
          "version" => "1"
        },
        %{
          "ref" =>
            "truth.orekit.leo_j2_drag_access_eclipse@sha256:9f417e4d0d0b76164aec758b937e0abae924394fb7ac1edee3d4ae4421662960",
          "version" => "1"
        }
      ],
      "model" => "fixed_step_earth_j2_with_co_rotating_reference_atmosphere_drag",
      "implementation" => "j2_drag",
      "validation_level" => "educational",
      "covered_regime" =>
        "general Earth/J2000/TDB LEO fixed-step RK4 remains educational; external state-error evidence covers the declared eight-case 250..800 km, 1..24 hour, 5..30 second sample envelope with fixed Earth constants and the built-in exponential-atmosphere/constant-rotation path",
      "tolerances" => %{
        "planning_horizon_s" => 86_400.0,
        "coarse_max_step_s" => 10.0,
        "fine_max_step_s" => 5.0,
        "coarse_fine_position_delta_km" => 1.0e-3,
        "coarse_fine_velocity_delta_km_s" => 1.0e-6,
        "external_position_max_component_error_m" => 0.01,
        "external_velocity_max_component_error_m_s" => 1.0e-5,
        "external_case_count" => 8,
        "external_state_sample_count" => 200
      },
      "evidence" => [
        "instantaneous total acceleration is checked against the declared component vector sum",
        "zero-density and zero-J2 controlled limits are checked against the scalar J2 and two-body-drag reference paths",
        "the 24-hour 10-second versus 5-second fixture is internal step convergence, not external acceptance",
        "the content-bound Apache Orekit 13.1.7 corpus independently checks 200 full-horizon states across six combined-force cases plus zero-density J2 and zero-J2 drag branches",
        "counterfactual tests perturb combined and controlled-branch position and velocity observations beyond the external tolerances"
      ],
      "known_limits" => J2Drag.model_limits()
    },
    "propagator.two_body" => %{
      "id" => "propagator.two_body",
      "datasets" => [],
      "model" => "point_mass_two_body",
      "implementation" => "two_body",
      "validation_level" => "educational",
      "covered_regime" =>
        "near-circular LEO demo and trade-study cases using fixed-step or explicit adaptive step-doubling RK4",
      "tolerances" => %{
        "position_km" => 1.0e-6,
        "velocity_km_s" => 1.0e-9,
        "energy_relative" => 1.0e-9
      },
      "evidence" => [
        "unit tests compare conserved orbital energy and angular momentum",
        "unit tests cover deterministic adaptive step-doubling assumptions",
        "backend comparison tests check Nx/EXLA variants against scalar two-body output"
      ],
      "known_limits" => [
        "fixed-step RK4 is the default; adaptive step-doubling is explicit and educational",
        "point-mass gravity only",
        "not flight-certified"
      ]
    },
    "propagator.j2" => %{
      "id" => "propagator.j2",
      "datasets" => [
        %{
          "ref" =>
            "truth.orekit.itrf_eop_mission_baseline@sha256:224ef648d622c17f693d6f2e1b899ff248a80b7d859fb1682ab3397185d5d746",
          "version" => "1"
        }
      ],
      "model" => "j2_perturbed_earth",
      "implementation" => "j2",
      "validation_level" => "educational",
      "covered_regime" => "LEO planning examples using fixed-step RK4",
      "tolerances" => %{
        "position_km" => 1.0e-5,
        "velocity_km_s" => 1.0e-8
      },
      "evidence" => [
        "unit tests compare deterministic scalar and EXLA J2 propagation",
        "scenario fixtures exercise repeated LEO propagation"
      ],
      "known_limits" => [
        "J2 is the only perturbation",
        "no drag, third-body, or adaptive integration",
        "not flight-certified"
      ]
    }
  }

  @impl true
  def records, do: Map.values(@records)

  # Every registered propagator backend (including other packages') plus the drag force model.
  @impl true
  def implementation_ids,
    do:
      Map.put(
        PropagatorRegistry.validation_ids(),
        AtmosphericDrag,
        "force_model.atmospheric_drag"
      )
end
