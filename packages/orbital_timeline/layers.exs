# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     paths: [
       "orbital/timeline"
     ]
   ]},
  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: ["orbital/timeline/contracts"]]},
  # Spec check modules: read the contract validators and are called by the specs.
  {:spec_checks,
   [
     paths: [
       "orbital/timeline/activity_lifecycle_state_checks",
       "orbital/timeline/activity_precondition_summary_spec/checks",
       "orbital/timeline/contracts/operational_timeline_validation",
       "orbital/timeline/contracts/timeline_transition_application_report_contracts",
       "orbital/timeline/contracts/timeline_transition_application_summary_contracts",
       "orbital/timeline/activity_state_spec/checks",
       "orbital/timeline/dependency_impact_summary_spec/checks",
       "orbital/timeline/diff_report_spec/checks",
       "orbital/timeline/diff_summary_spec/checks",
       "orbital/timeline/integrity_report_spec/checks",
       "orbital/timeline/lifecycle_state_summary_spec/checks",
       "orbital/timeline/operational_timeline_report_spec/checks",
       "orbital/timeline/preservation_checks",
       "orbital/timeline/publication_summary_spec/checks",
       "orbital/timeline/revision_spec/checks",
       "orbital/timeline/transition_application_checks"
     ]
   ]},
  # Shared fragments the specs nest.
  {:artifact_fragments,
   [
     paths: [
       "orbital/timeline/artifact_fragments"
     ]
   ]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital/timeline/activity_approval_state_spec",
       "orbital/timeline/activity_lifecycle_state_spec",
       "orbital/timeline/activity_precondition_summary_spec",
       "orbital/timeline/activity_state_spec",
       "orbital/timeline/activity_status_state_spec",
       "orbital/timeline/dependency_impact_summary_spec",
       "orbital/timeline/diff_report_spec",
       "orbital/timeline/diff_summary_spec",
       "orbital/timeline/integrity_report_spec",
       "orbital/timeline/lifecycle_state_summary_spec",
       "orbital/timeline/operational_timeline_report_spec",
       "orbital/timeline/preservation_report_spec",
       "orbital/timeline/preservation_status_spec",
       "orbital/timeline/publication_summary_spec",
       "orbital/timeline/revision_spec",
       "orbital/timeline/transition_application_report_spec",
       "orbital/timeline/transition_application_summary_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/timeline/artifact_catalog"
     ]
   ]}
]
