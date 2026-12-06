# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Operator review, operational readiness, scheduler handoff manifest, timeline feedback report,
  # the review contract helpers and the per-family review/handoff row specs.
  {:review,
   [
     # Namespace cycles between operator_review, operational_readiness, handoff_manifest and
     # timeline_feedback_report are carried over from the campaign layer (BUG-D1-1); R3 renames them.
     namespace_cycles: false,
     paths: ["orbital_dynamics"]
   ]}
]
