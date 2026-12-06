# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # The artifact contract catalogue. Its contracts check campaign artifacts
  # against their producers; campaign code validates through Orbital.Artifact.Catalog.
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Catalog export and lint, validation evidence, benchmarks, the public facade and mix tasks.
  {:harness,
   [
     paths: [
       "mix",
       "orbital_dynamics.ex",
       "orbital_dynamics/capability_catalog_spec",
       "orbital_dynamics/spec_catalog",
       "orbital_dynamics/benchmark",
       "orbital_dynamics/operational_scale",
       "orbital_dynamics/schema",
       "orbital_dynamics/study_result_artifact",
       "orbital_dynamics/validation"
     ]
   ]}
]
