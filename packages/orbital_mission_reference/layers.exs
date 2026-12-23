# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # J2 sampling and screening, reference manifest decoders and the reference mission.
  {:reference_adapters,
   [
     paths: [
       "orbital/mission_reference/design",
       "orbital/mission_reference/anchor_sampler",
       "orbital/mission_reference/trajectory_blocks",
       "orbital/mission_reference/path",
       "orbital/mission_reference/reference_mission",
       "orbital/mission_reference/reference_resolution",
       "orbital/mission_reference/refined_screen",
       "orbital/mission_reference/resource",
       "orbital/mission_reference/scheduling"
     ]
   ]},
  # Plan-revision state helpers the attitude reference runner calls.
  {:revision_state,
   [
     paths: [
       "orbital/mission_reference/plan_revision/continuation",
       "orbital/mission_reference/plan_revision/horizon_extension",
       "orbital/mission_reference/plan_revision/snapshot",
       "orbital/mission_reference/plan_revision/state_quality"
     ]
   ]},
  # The attitude reference runner.
  {:attitude,
   [
     paths: [
       "orbital/mission_reference/attitude"
     ]
   ]},
  # Plan revision and operations, which drive the attitude reference runner.
  {:revision,
   [
     paths: [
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
       "orbital/mission_reference/illumination_sizing",
       "orbital/mission_reference/imaging_study",
       "orbital/mission_reference/transceiver_study",
       "orbital/mission_reference/contact_study",
       "orbital/mission_reference/contact_replay",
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
