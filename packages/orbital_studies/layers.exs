# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Studies, mission plans, run records, checkpoints and result sets.
  {:records,
   [
     paths: [
       "orbital_dynamics/mission_plan",
       "orbital_dynamics/result_set",
       "orbital_dynamics/study",
       "orbital_dynamics/study_checkpoint",
       "orbital_dynamics/study_run"
     ]
   ]},
  # The JSON manifest loader and its section extension point.
  {:manifest, [paths: ["orbital_dynamics/study/manifest"]]},
  # Execution, result artifacts and manifest lint.
  {:execution,
   [
     paths: [
       "orbital_dynamics/study_result_artifact",
       "orbital_dynamics/study_runner"
     ]
   ]},
  # Manifest lint and study report mix tasks.
  {:tasks, [paths: ["mix"]]}
]
