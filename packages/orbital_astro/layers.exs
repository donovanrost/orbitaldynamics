# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Input validation shared by the models below.
  {:foundation,
   [
     paths: [
       "orbital",
       "orbital_dynamics/input_integrity",
       "orbital_dynamics/scenario_supervisor"
     ]
   ]},
  # Environment models, propagation and scenarios.
  {:dynamics,
   [
     paths: [
       "orbital_dynamics/access_geometry",
       "orbital_dynamics/batch_propagator",
       "orbital_dynamics/environment",
       "orbital_dynamics/force_models",
       "orbital_dynamics/frame_transform",
       "orbital_dynamics/propagator",
       "orbital_dynamics/propagators",
       "orbital_dynamics/scenario",
       "orbital_dynamics/scenario_runner"
     ]
   ]},
  # Spherical scene geometry.
  {:analysis, [paths: ["orbital_dynamics/spherical_scene"]]},
  # The application (scenario task supervisor).
  {:tasks, [paths: ["orbital_dynamics/application"]]}
]
