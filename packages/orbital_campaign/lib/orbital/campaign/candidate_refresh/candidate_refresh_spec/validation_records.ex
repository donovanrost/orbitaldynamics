defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ValidationRecords do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "event.access_windows",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => ["no terrain mask", "no refraction model beyond assumption metadata"]
               },
               "model" => %{"const" => "sampled_ground_station_access"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "event.access_windows.bracketed_bisection",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "no terrain mask",
                   "no refraction model beyond assumption metadata",
                   "opt-in roots solve elevation on cubic-Hermite interpolation between samples, not dense propagator output",
                   "one sign-changing root is selected per bracket; multiple crossings inside one sample interval are not resolved",
                   "internal analytical comparison only; no external validation or flight-fidelity claim"
                 ]
               },
               "model" => %{"const" => "cubic_hermite_bracketed_ground_station_access"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "event.eclipses",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => ["fixed Sun direction", "cylindrical shadow approximation"]
               },
               "model" => %{"const" => "cylindrical_central_body_shadow"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "event.eclipses.conical",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "spherical occulters",
                   "uniform solar disc",
                   "sample-cadence limited discovery"
                 ]
               },
               "model" => %{"const" => "finite_sun_spherical_occultation"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "event.ground_track_crossings",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "geocentric spherical coordinates",
                   "physical body-fixed mode uses the selected Earth orientation and time conversion"
                 ]
               },
               "model" => %{"const" => "sampled_geocentric_ground_track_crossing"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "event.target_visibility",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => ["no lighting categories", "no terrain or sensor-specific model"]
               },
               "model" => %{"const" => "sampled_target_visibility"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "force_model.atmospheric_drag",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "standalone_evaluator_two_body_drag_and_j2_drag_propagators_only",
                   "not_integrated_by_accelerated_propagators",
                   "constant_earth_rotation",
                   "no_winds",
                   "fixed_drag_area_and_coefficient",
                   "reference_atmosphere_not_space_weather_calibrated",
                   "not_flight_certified"
                 ]
               },
               "model" => %{"const" => "co_rotating_reference_atmosphere_drag"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "orbit_data.ccsds_oem_kvn",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "single object only",
                   "single selected sample only",
                   "duplicate single-value KVN fields are rejected",
                   "no interpolation despite OEM interpolation metadata",
                   "OEM covariance blocks are preserved as metadata-only evidence and are not propagated"
                 ]
               },
               "model" => %{"const" => "ccsds_oem_kvn_single_sample_cartesian_handoff"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "orbit_data.ccsds_opm_kvn",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "single object only",
                   "Earth center only",
                   "duplicate single-value KVN fields are rejected",
                   "EME2000/J2000/ICRF are mapped to earth_inertial_j2000 metadata",
                   "OPM spacecraft physical metadata is preserved as metadata-only evidence and is not propagated",
                   "OPM covariance matrices are preserved as metadata-only evidence and are not propagated",
                   "OPM maneuver metadata is preserved as metadata-only evidence and is not propagated"
                 ]
               },
               "model" => %{"const" => "ccsds_opm_kvn_single_object_cartesian_handoff"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "orbit_data.simple_json",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "no hidden unit conversion",
                   "no covariance propagation",
                   "caller must provide accepted source and quality metadata"
                 ]
               },
               "model" => %{"const" => "simple_json_cartesian_state_estimate_batch"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "orbit_data.tle_metadata",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "metadata only",
                   "mean-element altitude and regime values are preflight estimates, not SGP4 state outputs",
                   "single-object metadata preflight only",
                   "requires a separate SGP4 propagation regime before state generation",
                   "not interchangeable with accepted_planning_state.v1 Cartesian handoff"
                 ]
               },
               "model" => %{"const" => "tle_two_line_element_metadata_preflight"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "propagator.j2",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "J2 is the only perturbation",
                   "no drag, third-body, or adaptive integration",
                   "not flight-certified"
                 ]
               },
               "model" => %{"const" => "j2_perturbed_earth"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "propagator.j2_drag",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "earth_leo_only",
                   "tdb_seconds_since_j2000_only",
                   "fixed_spacecraft_mass_area_and_drag_coefficient",
                   "constant_earth_rotation",
                   "no_winds_or_space_weather_calibration",
                   "j2_only_gravity_perturbation",
                   "fixed_step_rk4_only",
                   "explicit_earth_leo_numeric_envelope",
                   "maximum_24_hour_duration",
                   "offline_atmosphere_providers_only",
                   "no_maneuvers_events_covariance_or_accelerated_backend",
                   "internal_step_convergence_not_external_acceptance",
                   "not_flight_certified"
                 ]
               },
               "model" => %{
                 "const" => "fixed_step_earth_j2_with_co_rotating_reference_atmosphere_drag"
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "propagator.two_body",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "fixed-step RK4 is the default; adaptive step-doubling is explicit and educational",
                   "point-mass gravity only",
                   "not flight-certified"
                 ]
               },
               "model" => %{"const" => "point_mass_two_body"}
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "propagator.two_body_drag",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "fixed_spacecraft_mass_area_and_drag_coefficient",
                   "constant_earth_rotation",
                   "no_winds",
                   "reference_atmosphere_not_space_weather_calibrated",
                   "point_mass_gravity_without_j2_or_higher_order_terms",
                   "fixed_step_only",
                   "not_flight_certified"
                 ]
               },
               "model" => %{
                 "const" => "fixed_step_point_mass_with_co_rotating_reference_atmosphere_drag"
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "propagator.two_body_nx",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => ["experimental accelerator path", "not a default performance win"]
               },
               "model" => %{"const" => "point_mass_two_body"}
             }
           }
         }
       ]}
    ]

  field :covered_regime, :string
  field :evidence, list_of(:string)
  field :id, :stable_id
  field :implementation, :string
  field :input_roles, list_of(:stable_id)
  field :known_limits, list_of(:string)
  field :model, :string
  field :tolerances, :map, schema: %{"additionalProperties" => true}

  field :validation_level,
        enum(["analysis", "artifact_contract", "assumption_declared", "educational", "validated"])
end
