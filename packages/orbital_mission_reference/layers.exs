# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Reference surface imaging model, J2 sampling and screening, reference manifest decoders and the reference mission.
  {:reference_adapters,
   [
     # Pre-R1 the namespace check saw one namespace here (BUG-R1-1).
     namespace_cycles: false,
     paths: [
       "orbital/mission_reference/j2_sampler",
       "orbital/mission_reference/models",
       "orbital/mission_reference/orbit_design",
       "orbital/mission_reference/path",
       "orbital/mission_reference/reference_mission",
       "orbital/mission_reference/reference_resolution",
       "orbital/mission_reference/refined_screen",
       "orbital/mission_reference/resource",
       "orbital/mission_reference/scheduling"
     ]
   ]},
  # Plan revision, operations and the attitude reference runner.
  {:revision,
   [
     # Pre-R1 the namespace check saw one namespace here (BUG-R1-1).
     namespace_cycles: false,
     paths: [
       "orbital/mission_reference/attitude",
       "orbital/mission_reference/operations",
       "orbital/mission_reference/plan_revision"
     ]
   ]},
  # Scaling study, wheel quality cases and the Orekit verification baselines.
  {:studies,
   [
     paths: [
       "orbital/mission_reference/attitude_path_check",
       "orbital/mission_reference/baseline_check",
       "orbital/mission_reference/constellation_benchmark",
       "orbital/mission_reference/constellation_scaling",
       "orbital/mission_reference/reaction_wheel_quality_cases",
       "orbital/mission_reference/verification_baseline",
       "orbital/mission_reference/wheel_check"
     ]
   ]},
  # The reference app's mission mix tasks.
  {:tasks,
   [
     paths: [
       "mix"
     ]
   ]}
]
