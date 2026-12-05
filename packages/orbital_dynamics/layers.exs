# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # Campaign planning, candidate refresh, operator review and Cadence import.
  {:campaign,
   [
     # BUG-D1-1: campaign_evidence (the family declarations) and the not yet migrated campaign
     # namespaces call each other; D4 removes the back-edges, then this option goes.
     namespace_cycles: false,
     paths: [
       "orbital_dynamics/access_event_result_admission",
       "orbital_dynamics/cadence_import",
       "orbital_dynamics/campaign_evidence",
       "orbital_dynamics/campaign_planner",
       "orbital_dynamics/candidate_refresh",
       "orbital_dynamics/collection_latency_objective_type",
       "orbital_dynamics/constraint",
       "orbital_dynamics/constraints",
       "orbital_dynamics/contract_registry",
       "orbital_dynamics/operational_readiness",
       "orbital_dynamics/operator_review",
       "orbital_dynamics/recommendation_risk_context",
       "orbital_dynamics/target_observation_objective_type",
       "orbital_dynamics/timeline_feedback",
       "orbital_dynamics/timeline_feedback_report"
     ]
   ]},
  # The artifact contract catalogue. Its contracts check campaign artifacts
  # against their producers; campaign code validates through
  # OrbitalDynamics.ContractRegistry, which this layer implements.
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Catalog export and lint, validation evidence, benchmarks, the public facade and mix tasks.
  {:harness,
   [
     paths: [
       "mix",
       "orbital_dynamics.ex",
       "orbital_dynamics/spec_catalog",
       "orbital_dynamics/benchmark",
       "orbital_dynamics/operational_scale",
       "orbital_dynamics/schema",
       "orbital_dynamics/study_result_artifact",
       "orbital_dynamics/test_suite",
       "orbital_dynamics/validation"
     ]
   ]}
]
