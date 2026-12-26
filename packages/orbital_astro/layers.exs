# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Input validation shared by the models below.
  {:foundation,
   [
     paths: [
       "orbital/astro/input_integrity",
       "orbital/astro/scenario_supervisor"
     ]
   ]},
  {:earth_orientation,
   [paths: ["orbital/astro/earth_orientation", "orbital/astro/tides/arguments"]]},
  {:reference_data, [paths: ["orbital/astro/reference_data"]]},
  # Environment models, propagation and scenarios.
  {:dynamics,
   [
     paths: [
       "orbital/astro/access_geometry",
       "orbital/astro/station_motion",
       "orbital/astro/tides/bodies",
       "orbital/astro/tides/phases",
       "orbital/astro/orbit_design",
       "orbital/astro/constellation",
       "orbital/astro/assumed_covariance",
       "orbital/astro/batch_propagator",
       "orbital/astro/environment",
       "orbital/astro/force_models",
       "orbital/astro/frame_transform",
       "orbital/astro/topocentric",
       "orbital/astro/pass_geometry",
       "orbital/astro/local_orbital_frame",
       "orbital/astro/propagator",
       "orbital/astro/propagators",
       "orbital/astro/state_covariance",
       "orbital/astro/trajectory_rows",
       "orbital/astro/scenario",
       "orbital/astro/scenario_runner"
     ]
   ]},
  # Spherical scene geometry.
  {:analysis,
   [
     paths: [
       "orbital/astro/surface_cap",
       "orbital/astro/trajectory",
       "orbital/astro/spherical_scene"
     ]
   ]},
  # The application (scenario task supervisor).
  {:tasks,
   [
     paths: [
       "orbital/astro/application",
       "orbital/astro/artifact_catalog"
     ]
   ]}
]
