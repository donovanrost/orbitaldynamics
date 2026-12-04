# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Layers marked acyclic must also have no dependency
# cycle between their top-level namespaces. Checked by:
#
#     mix orbital_dynamics.layers
#
[
  # Math, time, frames, state, identifiers and generic artifact validation.
  {:foundation,
   [
     acyclic: true,
     paths: [
       "orbital_dynamics/arguments",
       "orbital_dynamics/artifact",
       "orbital_dynamics/central_body",
       "orbital_dynamics/contact_direction",
       "orbital_dynamics/epoch",
       "orbital_dynamics/frame",
       "orbital_dynamics/ground_station",
       "orbital_dynamics/input_integrity",
       "orbital_dynamics/maneuver",
       "orbital_dynamics/orbit_elements",
       "orbital_dynamics/pointing",
       "orbital_dynamics/quaternion",
       "orbital_dynamics/runtime_telemetry",
       "orbital_dynamics/spacecraft",
       "orbital_dynamics/state_vector",
       "orbital_dynamics/target",
       "orbital_dynamics/trajectory",
       "orbital_dynamics/units",
       "orbital_dynamics/vector3"
     ]
   ]},
  # Environment models, propagation, scenarios, orbit data and model validation records.
  {:dynamics,
   [
     acyclic: true,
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
     acyclic: true,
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
  # The MissionAnalysis engine: opportunities, attitude, paths, resources, scheduling and plan revision.
  {:mission_analysis,
   [
     acyclic: true,
     paths: [
       "orbital_dynamics/mission_analysis"
     ]
   ]},
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     acyclic: true,
     paths: [
       "orbital_dynamics/activity",
       "orbital_dynamics/activity_template_catalog",
       "orbital_dynamics/authority_context",
       "orbital_dynamics/communications",
       "orbital_dynamics/maneuver_review",
       "orbital_dynamics/mission_plan",
       "orbital_dynamics/policy",
       "orbital_dynamics/resource_filter",
       "orbital_dynamics/resource_projection",
       "orbital_dynamics/resource_state_trace",
       "orbital_dynamics/resource_summary",
       "orbital_dynamics/subsystem_model",
       "orbital_dynamics/timeline"
     ]
   ]},
  # Study manifests, runs, checkpoints and result sets.
  {:study_pipeline,
   [
     paths: [
       "orbital_dynamics/result_set",
       "orbital_dynamics/study",
       "orbital_dynamics/study_checkpoint",
       "orbital_dynamics/study_run",
       "orbital_dynamics/study_runner"
     ]
   ]},
  # Campaign planning, candidate refresh, operator review and Cadence import.
  {:campaign,
   [
     paths: [
       "orbital_dynamics/access_event_result_admission",
       "orbital_dynamics/cadence_import",
       "orbital_dynamics/campaign_planner",
       "orbital_dynamics/candidate_refresh",
       "orbital_dynamics/collection_latency_objective_type",
       "orbital_dynamics/constraint",
       "orbital_dynamics/constraints",
       "orbital_dynamics/operational_readiness",
       "orbital_dynamics/operator_review",
       "orbital_dynamics/recommendation_risk_context",
       "orbital_dynamics/target_observation_objective_type",
       "orbital_dynamics/timeline_feedback"
     ]
   ]},
  # The artifact contract catalogue. Its contracts check campaign artifacts
  # against their producers; campaign code validates through
  # OrbitalDynamics.Artifact.ContractRegistry, which this layer implements.
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Catalog export and lint, validation evidence, benchmarks, the public facade and mix tasks.
  {:harness,
   [
     paths: [
       "mix",
       "orbital_dynamics.ex",
       "orbital_dynamics/application",
       "orbital_dynamics/benchmark",
       "orbital_dynamics/operational_scale",
       "orbital_dynamics/release",
       "orbital_dynamics/result_set/artifact",
       "orbital_dynamics/schema",
       "orbital_dynamics/study/benchmark",
       "orbital_dynamics/test_suite",
       "orbital_dynamics/validation"
     ]
   ]}
]
