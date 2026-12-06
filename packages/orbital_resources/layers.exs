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
       "orbital/resources",
       "orbital_dynamics/contracts",
       "orbital_dynamics/resource_filter",
       "orbital_dynamics/resource_projection",
       "orbital_dynamics/resource_state_trace",
       "orbital_dynamics/resource_summary",
       "orbital_dynamics/subsystem_model"
     ]
   ]},
  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital_dynamics/resource_filter/report_spec",
       "orbital_dynamics/resource_filter/summary_spec",
       "orbital_dynamics/resource_projection/flow_summary_spec",
       "orbital_dynamics/resource_projection/report_spec",
       "orbital_dynamics/resource_state_trace/trace_spec",
       "orbital_dynamics/resource_summary/report_spec",
       "orbital_dynamics/subsystem_model/capability_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog, [paths: ["orbital_dynamics/resources/artifact_catalog"]]}
]
