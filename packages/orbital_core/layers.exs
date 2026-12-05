# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # Runtime telemetry.
  {:foundation, [paths: ["orbital_dynamics/runtime_telemetry"]]},
  # Orbit data and model validation records.
  {:dynamics,
   [
     paths: [
       "orbital_dynamics/model_validation",
       "orbital_dynamics/orbit_data"
     ]
   ]},
  # Search and optimization.
  {:analysis,
   [
     paths: [
       "orbital_dynamics/optimizer",
       "orbital_dynamics/search"
     ]
   ]}
]
