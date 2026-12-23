# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  {:attitude, [paths: ["orbital/attitude"]]},
  {:dynamics, [paths: ["orbital/attitude/dynamics"]]}
]
