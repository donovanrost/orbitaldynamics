# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # The independent plan checker (depends on no engine module).
  {:plan_validation,
   [
     paths: [
       "orbital_dynamics/mission_analysis/plan_validation"
     ]
   ]},
  # The validate mix task.
  {:tasks,
   [
     paths: [
       "mix"
     ]
   ]}
]
