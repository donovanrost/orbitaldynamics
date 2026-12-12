# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  {:maneuver_design, [paths: ["orbital/maneuver_design"]]},
  {:station_keeping, [paths: ["orbital/station_keeping"]]}
]
