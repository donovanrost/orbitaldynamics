# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Producers, row builders and helpers.
  {:producers,
   [
     paths: [
       "orbital"
     ]
   ]},
  # Hand-written contract validators; they read producers.
  {:contracts,
   [
     paths: [
       "orbital/review/contracts"
     ]
   ]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital/review/handoff_manifest/manifest_spec",
       "orbital/review/handoff_manifest/manifest_spec/checks",
       "orbital/review/handoff_manifest/manifest_spec/contracts",
       "orbital/review/operational_readiness/quality_gate_summary_spec",
       "orbital/review/timeline_feedback/report_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/review/artifact_catalog"
     ]
   ]}
]
