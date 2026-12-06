# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Evidence collection for campaign planning: families, source reports, pressure branches,
  # candidate-refresh feedback and the objective helpers they share.
  {:campaign_evidence,
   [
     # BUG-G2-1: campaign_evidence, campaign_planner and candidate_refresh namespaces still call
     # each other; R3 renames them and a follow-up splits the namespaces.
     namespace_cycles: false,
     paths: ["orbital_dynamics"]
   ]}
]
