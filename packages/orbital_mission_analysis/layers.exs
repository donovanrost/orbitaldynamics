# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # MissionAnalysis foundation: assets, requests, the model and path-check behaviours, evidence data, support helpers, work budget and motion primitives.
  {:mission_foundation,
   [
     paths: [
       "orbital/mission_analysis/admission",
       "orbital/mission_analysis/asset",
       "orbital/mission_analysis/budget",
       "orbital/mission_analysis/command_limits",
       "orbital/mission_analysis/model",
       "orbital/mission_analysis/native",
       "orbital/mission_analysis/native_data",
       "orbital/mission_analysis/path/check",
       "orbital/mission_analysis/path/check_result",
       "orbital/mission_analysis/report_data",
       "orbital/mission_analysis/verification_evidence",
       "orbital/mission_analysis/request",
       "orbital/mission_analysis/scratch",
       "orbital/mission_analysis/support",
       "orbital/mission_analysis/window_refinement"
     ]
   ]},
  # Engine parts: fixed-attitude model, path checks and runner, opportunity search, attitude profile/horizon, and the screening behaviours.
  {:mission_parts,
   [
     paths: [
       "orbital/mission_analysis/attitude/horizon",
       "orbital/mission_analysis/attitude/detours",
       "orbital/mission_analysis/attitude/timeline",
       "orbital/mission_analysis/attitude/tracking",
       "orbital/mission_analysis/attitude/plan",
       "orbital/mission_analysis/attitude/report",
       "orbital/mission_analysis/discovery_batch",
       "orbital/mission_analysis/discovery",
       "orbital/mission_analysis/sparse_discovery",
       "orbital/mission_analysis/models",
       "orbital/mission_analysis/opportunity",
       "orbital/mission_analysis/opportunity_partitions",
       "orbital/mission_analysis/pair_screen",
       "orbital/mission_analysis/path/checks",
       "orbital/mission_analysis/path/batch",
       "orbital/mission_analysis/path/clearance",
       "orbital/mission_analysis/path/interval_index",
       "orbital/mission_analysis/path/policy",
       "orbital/mission_analysis/path/runner",
       "orbital/mission_analysis/screening"
     ]
   ]},
  # Resource models and runner; read the attitude horizon and profile above.
  {:mission_resources,
   [
     paths: [
       "orbital/mission_analysis/resource"
     ]
   ]},
  # Attitude policy: reads the resource policy and reaction-wheel models.
  {:mission_attitude_policy,
   [
     paths: [
       "orbital/mission_analysis/attitude/policy"
     ]
   ]},
  # Engine scheduling: policy, availability, command delivery, commitments, explanation and strategies.
  {:mission_scheduling,
   [
     paths: [
       "orbital/mission_analysis/scheduling"
     ]
   ]},
  # Engine attitude evaluator: attitude-aware schedule evaluation over scheduling, path and resource parts.
  {:mission_attitude,
   [
     paths: [
       "orbital/mission_analysis/attitude/evaluator"
     ]
   ]},
  # Engine runner: `MissionAnalysis.run/4`. Any MissionAnalysis file not listed in another
  # mission layer defaults here, so it may not depend on adapters, revision or studies.
  {:mission_runner,
   [
     paths: [
       "orbital/mission_analysis"
     ]
   ]},
  # Engine-owned study runners and the quality-case fixtures the scheduler tests share.
  {:mission_studies,
   [
     paths: [
       "orbital/mission_analysis/assignment_quality_cases",
       "orbital/mission_analysis/repeated_service_quality_cases",
       "orbital/mission_analysis/resolution_study",
       "orbital/mission_analysis/trade_study"
     ]
   ]}
]
