# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  {:antenna, paths: ["orbital/link/antenna", "orbital/link/polarization"]},
  {:atmosphere, paths: ["orbital/link/atmosphere"]},
  {:radio_path, paths: ["orbital/link/radio_path"]},
  {:transmission, paths: ["orbital/link/transmission"]},
  {:capacity, paths: ["orbital/link/capacity"]},
  {:optical, paths: ["orbital/link/optical"]},
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     paths: [
       "orbital/link/downlink_link_budget",
       "orbital/link/pass_capacity"
     ]
   ]},
  {:contact_capacity, paths: ["orbital/link/contact_capacity"]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/link/artifact_catalog"
     ]
   ]}
]
