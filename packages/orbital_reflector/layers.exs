# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Illumination model, reflected-beam check and its interval proofs.
  {:reflector,
   [
     paths: [
       "orbital_dynamics/mission_analysis/models/illumination",
       "orbital_dynamics/mission_analysis/path/beam_intervals",
       "orbital_dynamics/mission_analysis/path/checks/reflected_beam"
     ]
   ]}
]
