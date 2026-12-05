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
     # The contract helpers and the resource producers reference each other (BUG-C5d-1).
     namespace_cycles: false,
     paths: [
       "orbital_dynamics/activity",
       "orbital_dynamics/activity_template_catalog",
       "orbital_dynamics/authority_context",
       "orbital_dynamics/communications",
       "orbital_dynamics/contracts",
       "orbital_dynamics/maneuver_review",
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
  # Policy export mix task.
  {:tasks, [paths: ["mix"]]}
]
