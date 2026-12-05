# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  {:evidence, [paths: ["orbital/evidence"]]},
  # Mix tasks (event-search verification, test sharding).
  {:tasks, [paths: ["mix"]]}
]
