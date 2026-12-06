# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # Campaign planning, candidate refresh, operator review and scheduler handoff.
  {:campaign,
   [
     # BUG-D1-1: still a cycle after D4 (handoff_manifest, campaign_evidence, campaign_planner,
     # candidate_refresh, operational_readiness, operator_review, timeline_feedback_report). The
     # remaining upward edges are listed in refactor/analysis/campaign_back_edges.txt; G2/G3
     # split the namespaces and this option goes.
     namespace_cycles: false,
     paths: [
       "orbital_dynamics/access_event_result_admission",
       "orbital_dynamics/cadence",
       "orbital_dynamics/campaign_evidence",
       "orbital_dynamics/campaign_planner",
       "orbital_dynamics/candidate_refresh",
       "orbital_dynamics/collection_latency_objective_type",
       "orbital_dynamics/constraint",
       "orbital_dynamics/constraints",
       "orbital_dynamics/handoff_manifest",
       "orbital_dynamics/operational_readiness",
       "orbital_dynamics/operator_review",
       "orbital_dynamics/recommendation_risk_context",
       "orbital_dynamics/target_observation_objective_type",
       "orbital_dynamics/timeline_feedback",
       "orbital_dynamics/timeline_feedback_report"
     ]
   ]},
  # The artifact contract catalogue. Its contracts check campaign artifacts
  # against their producers; campaign code validates through Orbital.Artifact.Catalog.
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Catalog export and lint, validation evidence, benchmarks, the public facade and mix tasks.
  {:harness,
   [
     paths: [
       "mix",
       "orbital_dynamics.ex",
       "orbital_dynamics/capability_catalog_spec",
       "orbital_dynamics/spec_catalog",
       "orbital_dynamics/benchmark",
       "orbital_dynamics/operational_scale",
       "orbital_dynamics/schema",
       "orbital_dynamics/study_result_artifact",
       "orbital_dynamics/validation"
     ]
   ]}
]
