# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Event search engine, detectors and the event catalog.
  {:analysis,
   [
     paths: [
       "orbital/events"
     ]
   ]},
  # The event demo mix task.
  {:tasks,
   [
     paths: [
       "mix"
     ]
   ]}
]
