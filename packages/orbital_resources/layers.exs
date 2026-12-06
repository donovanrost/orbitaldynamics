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
       "orbital/resources/contracts",
       "orbital/resources/resource_filter",
       "orbital/resources/resource_filter/report_spec/checks",
       "orbital/resources/resource_filter/summary_spec/checks",
       "orbital/resources/resource_projection",
       "orbital/resources/resource_projection/flow_summary_spec/checks",
       "orbital/resources/resource_projection/report_spec/checks",
       "orbital/resources/resource_state_trace",
       "orbital/resources/resource_summary",
       "orbital/resources/resource_summary/report_spec/checks",
       "orbital/resources/source_window_lineage",
       "orbital/resources/subsystem_model"
     ]
   ]},
  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: []]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital/resources/resource_filter/report_spec",
       "orbital/resources/resource_filter/summary_spec",
       "orbital/resources/resource_projection/flow_summary_spec",
       "orbital/resources/resource_projection/report_spec",
       "orbital/resources/resource_state_trace/trace_spec",
       "orbital/resources/resource_summary/report_spec",
       "orbital/resources/subsystem_model/capability_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/resources/artifact_catalog"
     ]
   ]}
]
