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
  # Engine-owned study runners and the quality-case fixtures the scheduler tests share.
  {:mission_studies,
   [
     paths: [
       "orbital_dynamics/mission_analysis/assignment_quality_cases",
       "orbital_dynamics/mission_analysis/repeated_service_quality_cases",
       "orbital_dynamics/mission_analysis/resolution_study",
       "orbital_dynamics/mission_analysis/trade_study"
     ]
   ]}
]
