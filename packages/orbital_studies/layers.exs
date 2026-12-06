# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Studies, mission plans, run records, checkpoints and result sets.
  {:records,
   [
     paths: [
       "orbital/studies/checkpoint",
       "orbital/studies/checkpoint_spec",
       "orbital/studies/mission_plan",
       "orbital/studies/result_set",
       "orbital/studies/run",
       "orbital/studies/study"
     ]
   ]},
  # The JSON manifest loader and its section extension point.
  {:manifest,
   [
     paths: [
       "orbital/studies/manifest",
       "orbital_dynamics/schema/study_manifest"
     ]
   ]},
  # Execution, result artifacts and manifest lint.
  {:execution,
   [
     paths: [
       "orbital/studies/result_artifact",
       "orbital/studies/runner"
     ]
   ]},
  # Manifest lint and study report mix tasks.
  {:tasks,
   [
     paths: [
       "mix",
       "orbital/studies/artifact_catalog"
     ]
   ]}
]
