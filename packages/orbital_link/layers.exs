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
       "orbital/link",
       "orbital_dynamics/communications"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog, [paths: ["orbital_dynamics/link/artifact_catalog"]]}
]
