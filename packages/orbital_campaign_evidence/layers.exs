# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Evidence collection for campaign planning: families, source reports, pressure branches,
  # candidate-refresh feedback and the objective helpers they share.
  {:campaign_evidence,
   [
     # BUG-G2-1 (kept, see its entry for the cycles and the plan): `candidate_refresh` and
     # `families` call each other, plus five small single-file cycles.
     namespace_cycles: false,
     paths: ["orbital"]
   ]}
]
