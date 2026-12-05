# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     paths: [
       "orbital_dynamics/activity",
       "orbital_dynamics/activity_template_catalog",
       "orbital_dynamics/authority_context",
       "orbital_dynamics/communications",
       "orbital_dynamics/maneuver_review",
       "orbital_dynamics/mission_plan",
       "orbital_dynamics/planning/artifact_catalog",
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
  # Manifest lint, study report and policy export mix tasks.
  {:tasks, [paths: ["mix"]]}
]
