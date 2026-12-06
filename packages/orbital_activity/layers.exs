# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     # Moved contract helpers, specs and resource producers reference each other (BUG-R1-1, BUG-C5d-1, DEC-C5c-4).
     namespace_cycles: false,
     paths: [
       "orbital/activity/contact_direction",
       "orbital_dynamics/activity",
       "orbital_dynamics/activity_template_catalog",
       "orbital_dynamics/contracts",
       "orbital_dynamics/timeline"
     ]
   ]},
  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Shared fragments the specs nest.
  {:artifact_fragments, [paths: ["orbital_dynamics/planning/artifact_fragments"]]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital_dynamics/activity/planned_activity_spec",
       "orbital_dynamics/activity_template_catalog/template_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog, [paths: ["orbital_dynamics/activity/artifact_catalog"]]}
]
