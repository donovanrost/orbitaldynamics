# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Reference surface imaging model, J2 sampling and screening, reference manifest decoders and the reference mission.
  {:reference_adapters,
   [
     paths: [
       "orbital_dynamics/mission_analysis/j2_sampler",
       "orbital_dynamics/mission_analysis/models/imaging",
       "orbital_dynamics/mission_analysis/orbit_design",
       "orbital_dynamics/mission_analysis/path/limb_intervals",
       "orbital_dynamics/mission_analysis/path/reference",
       "orbital_dynamics/mission_analysis/reference_mission",
       "orbital_dynamics/mission_analysis/reference_resolution",
       "orbital_dynamics/mission_analysis/refined_screen",
       "orbital_dynamics/mission_analysis/resource/idle_battery",
       "orbital_dynamics/mission_analysis/resource/reference",
       "orbital_dynamics/mission_analysis/scheduling/reference"
     ]
   ]},
  # Plan revision, operations and the attitude reference runner.
  {:revision,
   [
     paths: [
       "orbital_dynamics/mission_analysis/attitude/reference",
       "orbital_dynamics/mission_analysis/operations",
       "orbital_dynamics/mission_analysis/plan_revision"
     ]
   ]},
  # Scaling study, wheel quality cases and the Orekit verification baselines.
  {:studies,
   [
     paths: [
       "orbital_dynamics/mission_analysis/attitude_path_check",
       "orbital_dynamics/mission_analysis/baseline_check",
       "orbital_dynamics/mission_analysis/constellation_benchmark",
       "orbital_dynamics/mission_analysis/constellation_scaling",
       "orbital_dynamics/mission_analysis/reaction_wheel_quality_cases",
       "orbital_dynamics/mission_analysis/verification_baseline",
       "orbital_dynamics/mission_analysis/wheel_check"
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
