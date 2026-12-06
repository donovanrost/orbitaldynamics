# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Constellation, maintenance and service-workload benchmarks and assessment.
  {:studies,
   [
     paths: [
       "orbital/bench"
     ]
   ]},
  # Benchmark mix tasks.
  {:tasks,
   [
     paths: [
       "mix"
     ]
   ]}
]
