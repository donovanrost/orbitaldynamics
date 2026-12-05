# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital_dynamics.layers
#
[
  # Math, time, frames, state, identifiers and generic artifact validation.
  {:foundation,
   [
     paths: [
       "orbital_dynamics/arguments",
       "orbital_dynamics/artifact",
       "orbital_dynamics/central_body",
       "orbital_dynamics/contact_direction",
       "orbital_dynamics/epoch",
       "orbital_dynamics/frame",
       "orbital_dynamics/ground_station",
       "orbital_dynamics/input_integrity",
       "orbital_dynamics/maneuver",
       "orbital_dynamics/orbit_elements",
       "orbital_dynamics/pointing",
       "orbital_dynamics/quaternion",
       "orbital_dynamics/runtime_telemetry",
       "orbital_dynamics/spacecraft",
       "orbital_dynamics/state_vector",
       "orbital_dynamics/target",
       "orbital_dynamics/trajectory",
       "orbital_dynamics/units",
       "orbital_dynamics/vector3"
     ]
   ]},
  # Environment models, propagation, scenarios, orbit data and model validation records.
  {:dynamics,
   [
     paths: [
       "orbital_dynamics/access_geometry",
       "orbital_dynamics/batch_propagator",
       "orbital_dynamics/environment",
       "orbital_dynamics/force_models",
       "orbital_dynamics/frame_transform",
       "orbital_dynamics/model_validation",
       "orbital_dynamics/orbit_data",
       "orbital_dynamics/propagator",
       "orbital_dynamics/propagators",
       "orbital_dynamics/scenario",
       "orbital_dynamics/scenario_runner"
     ]
   ]},
  # Event search engine, detectors, event catalog, spherical geometry, search and optimization.
  {:analysis,
   [
     paths: [
       "orbital_dynamics/event_detector",
       "orbital_dynamics/event_detectors",
       "orbital_dynamics/event_search",
       "orbital_dynamics/event_timing",
       "orbital_dynamics/events",
       "orbital_dynamics/optimizer",
       "orbital_dynamics/search",
       "orbital_dynamics/spherical_scene"
     ]
   ]},
  # The MissionAnalysis engine: opportunities, attitude, paths, resources, scheduling and plan revision.
  {:mission_analysis,
   [
     paths: [
       "orbital_dynamics/mission_analysis"
     ]
   ]},
  # The application (scenario task supervisor) and the mission analysis, event demo and layering mix tasks.
  {:tasks, [paths: ["mix", "orbital_dynamics/application"]]}
]
