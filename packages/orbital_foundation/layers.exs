# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Math, time, frames, state, and identifiers.
  {:foundation,
   [
     paths: [
       "orbital",
       "orbital_dynamics/arguments",
       "orbital_dynamics/central_body",
       "orbital_dynamics/contact_direction",
       "orbital_dynamics/epoch",
       "orbital_dynamics/frame",
       "orbital_dynamics/maneuver",
       "orbital_dynamics/orbit_elements",
       "orbital_dynamics/pointing",
       "orbital_dynamics/quaternion",
       "orbital_dynamics/runtime_telemetry",
       "orbital_dynamics/spacecraft",
       "orbital_dynamics/state_vector",
       "orbital_dynamics/surface_site",
       "orbital_dynamics/trajectory",
       "orbital_dynamics/units",
       "orbital_dynamics/vector3"
     ]
   ]}
]
