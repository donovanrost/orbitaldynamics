# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  {:campaign,
   [
     # Namespace cycles carried over from the campaign layer (BUG-D1-1); a follow-up splits the namespaces.
     namespace_cycles: false,
     paths: ["orbital"]
   ]}
]
