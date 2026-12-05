# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Constellation, maintenance and service-workload benchmarks and assessment.
  {:studies,
   [
     paths: [
       "orbital_dynamics/mission_analysis/constellation_assessment",
       "orbital_dynamics/mission_analysis/maintenance_work_benchmark",
       "orbital_dynamics/mission_analysis/service_workload"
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
