# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # Math, time, frames, state, identifiers and generic artifact validation.
  {:foundation,
   [
     paths: [
       "orbital_dynamics/arguments",
       "orbital_dynamics/artifact",
       "orbital_dynamics/central_body",
       "orbital_dynamics/contact_direction",
       "orbital_dynamics/epoch",
       "orbital_dynamics/frame",
       "orbital_dynamics/input_integrity",
       "orbital_dynamics/maneuver",
       "orbital_dynamics/orbit_elements",
       "orbital_dynamics/pointing",
       "orbital_dynamics/quaternion",
       "orbital_dynamics/runtime_telemetry",
       "orbital_dynamics/spacecraft",
       "orbital_dynamics/state_vector",
       "orbital_dynamics/surface_site",
       "orbital_dynamics/trajectory",
       "orbital_dynamics/units",
       "orbital_dynamics/vector3"
     ]
   ]},
  # Environment models, propagation, scenarios, orbit data and model validation records.
  {:dynamics,
   [
     paths: [
       "orbital_dynamics/access_geometry",
       "orbital_dynamics/batch_propagator",
       "orbital_dynamics/environment",
       "orbital_dynamics/force_models",
       "orbital_dynamics/frame_transform",
       "orbital_dynamics/model_validation",
       "orbital_dynamics/orbit_data",
       "orbital_dynamics/propagator",
       "orbital_dynamics/propagators",
       "orbital_dynamics/scenario",
       "orbital_dynamics/scenario_runner"
     ]
   ]},
  # Event search engine, detectors, event catalog, spherical geometry, search and optimization.
  {:analysis,
   [
     paths: [
       "orbital_dynamics/event_detector",
       "orbital_dynamics/event_detectors",
       "orbital_dynamics/event_search",
       "orbital_dynamics/event_timing",
       "orbital_dynamics/events",
       "orbital_dynamics/optimizer",
       "orbital_dynamics/search",
       "orbital_dynamics/spherical_scene"
     ]
   ]},
  # MissionAnalysis foundation: assets, requests, the model and path-check behaviours, evidence data, support helpers, work budget and motion primitives.
  {:mission_foundation,
   [
     paths: [
       "orbital_dynamics/mission_analysis/asset",
       "orbital_dynamics/mission_analysis/budget",
       "orbital_dynamics/mission_analysis/command_limits",
       "orbital_dynamics/mission_analysis/model",
       "orbital_dynamics/mission_analysis/motion",
       "orbital_dynamics/mission_analysis/native_data",
       "orbital_dynamics/mission_analysis/path/check",
       "orbital_dynamics/mission_analysis/path/check_result",
       "orbital_dynamics/mission_analysis/report_data",
       "orbital_dynamics/mission_analysis/request",
       "orbital_dynamics/mission_analysis/support",
       "orbital_dynamics/mission_analysis/window_refinement"
     ]
   ]},
  # Independent plan validation: depends on the foundation only (command limits are a shared constant), never on the engine.
  {:mission_plan_validation,
   [
     paths: [
       "orbital_dynamics/mission_analysis/plan_validation"
     ]
   ]},
  # Engine parts: fixed-attitude model, path checks and runner, resource models and runner, opportunity search, attitude policy/profile/horizon, and the screening behaviours.
  {:mission_parts,
   [
     paths: [
       "orbital_dynamics/mission_analysis/attitude",
       "orbital_dynamics/mission_analysis/discovery_batch",
       "orbital_dynamics/mission_analysis/models/fixed_attitude",
       "orbital_dynamics/mission_analysis/opportunity",
       "orbital_dynamics/mission_analysis/pair_screen",
       "orbital_dynamics/mission_analysis/path",
       "orbital_dynamics/mission_analysis/resource",
       "orbital_dynamics/mission_analysis/screening"
     ]
   ]},
  # Engine scheduling: policy, availability, command delivery, commitments, explanation and strategies.
  {:mission_scheduling,
   [
     paths: [
       "orbital_dynamics/mission_analysis/scheduling"
     ]
   ]},
  # Engine attitude evaluator: attitude-aware schedule evaluation over scheduling, path and resource parts.
  {:mission_attitude,
   [
     paths: [
       "orbital_dynamics/mission_analysis/attitude/evaluator"
     ]
   ]},
  # Engine runner: `MissionAnalysis.run/4`. Any MissionAnalysis file not listed in another
  # mission layer defaults here, so it may not depend on adapters, revision or studies.
  {:mission_runner, [paths: ["orbital_dynamics/mission_analysis"]]},
  # Reference adapters: built-in surface and illumination models, reflected-beam checks and proofs, J2 sampling and screening, reference manifest decoders and the reference mission.
  {:mission_reference_adapters,
   [
     paths: [
       "orbital_dynamics/mission_analysis/attitude_path_check",
       "orbital_dynamics/mission_analysis/j2_sampler",
       "orbital_dynamics/mission_analysis/models/illumination",
       "orbital_dynamics/mission_analysis/models/imaging",
       "orbital_dynamics/mission_analysis/orbit_design",
       "orbital_dynamics/mission_analysis/path/beam_intervals",
       "orbital_dynamics/mission_analysis/path/checks/reflected_beam",
       "orbital_dynamics/mission_analysis/path/limb_intervals",
       "orbital_dynamics/mission_analysis/path/reference",
       "orbital_dynamics/mission_analysis/reference_mission",
       "orbital_dynamics/mission_analysis/reference_resolution",
       "orbital_dynamics/mission_analysis/refined_screen",
       "orbital_dynamics/mission_analysis/resource/idle_battery",
       "orbital_dynamics/mission_analysis/resource/reference",
       "orbital_dynamics/mission_analysis/sampled_screen",
       "orbital_dynamics/mission_analysis/scheduling/reference"
     ]
   ]},
  # Plan revision, operations and the attitude reference runner.
  {:mission_revision,
   [
     paths: [
       "orbital_dynamics/mission_analysis/attitude/reference",
       "orbital_dynamics/mission_analysis/operations",
       "orbital_dynamics/mission_analysis/plan_revision"
     ]
   ]},
  # Studies, benchmarks, quality cases and verification baselines.
  {:mission_studies,
   [
     paths: [
       "orbital_dynamics/mission_analysis/assignment_quality_cases",
       "orbital_dynamics/mission_analysis/baseline_check",
       "orbital_dynamics/mission_analysis/constellation_assessment",
       "orbital_dynamics/mission_analysis/constellation_benchmark",
       "orbital_dynamics/mission_analysis/constellation_scaling",
       "orbital_dynamics/mission_analysis/maintenance_work_benchmark",
       "orbital_dynamics/mission_analysis/reaction_wheel_quality_cases",
       "orbital_dynamics/mission_analysis/repeated_service_quality_cases",
       "orbital_dynamics/mission_analysis/resolution_study",
       "orbital_dynamics/mission_analysis/service_workload",
       "orbital_dynamics/mission_analysis/trade_study",
       "orbital_dynamics/mission_analysis/verification_baseline",
       "orbital_dynamics/mission_analysis/wheel_check"
     ]
   ]},
  # The application (scenario task supervisor) and the mission analysis, event demo and layering mix tasks.
  {:tasks, [paths: ["mix", "orbital_dynamics/application"]]}
]
