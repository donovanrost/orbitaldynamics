# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     paths: [
       "orbital/resources/native",
       "orbital/resources/resource_filter",
       "orbital/resources/resource_projection",
       "orbital/resources/resource_state_trace",
       "orbital/resources/resource_summary",
       "orbital/resources/source_window_lineage",
       "orbital/resources/subsystem_model"
     ]
   ]},
  # Hand-written contract validators that spec `Checks` modules call.
  {:contracts, [paths: ["orbital/resources/contracts"]]},
  # Spec check modules: read the contract validators and are called by the specs.
  {:spec_checks,
   [
     paths: [
       "orbital/resources/resource_filter/report_spec/checks",
       "orbital/resources/resource_filter/summary_spec/checks",
       "orbital/resources/resource_projection/flow_summary_spec/checks",
       "orbital/resources/resource_projection/report_spec/checks",
       "orbital/resources/resource_summary/report_spec/checks"
     ]
   ]},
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
