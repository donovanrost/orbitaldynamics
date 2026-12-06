# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by:
#
#     mix orbital.layers
#
[
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
      # Moved contract helpers, specs and resource producers reference each other (BUG-R1-1, BUG-C5d-1, DEC-C5c-4).
     namespace_cycles: false,
     paths: [
       "orbital_dynamics/activity",
       "orbital_dynamics/activity_template_catalog",
       "orbital_dynamics/authority_context",
       "orbital_dynamics/communications",
       "orbital_dynamics/contracts",
       "orbital_dynamics/maneuver_review",
       "orbital_dynamics/policy",
       "orbital_dynamics/resource_filter",
       "orbital_dynamics/resource_projection",
       "orbital_dynamics/resource_state_trace",
       "orbital_dynamics/resource_summary",
       "orbital_dynamics/subsystem_model",
       "orbital_dynamics/timeline",
       "orbital_dynamics/timeline_feedback"
     ]
   ]},
  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Shared fragments the specs nest.
  {:artifact_fragments, [paths: ["orbital_dynamics/planning/artifact_fragments"]]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital_dynamics/activity/planned_activity_spec",
       "orbital_dynamics/activity_template_catalog/template_spec",
       "orbital_dynamics/authority_context/context_spec",
       "orbital_dynamics/maneuver_review/recommendation_spec",
       "orbital_dynamics/maneuver_review/report_spec",
       "orbital_dynamics/policy/approval_requirement_spec",
       "orbital_dynamics/policy/policy_decision_spec",
       "orbital_dynamics/timeline/activity_approval_state_spec",
       "orbital_dynamics/timeline/activity_lifecycle_state_spec",
       "orbital_dynamics/timeline/activity_precondition_summary_spec",
       "orbital_dynamics/timeline/activity_state_spec",
       "orbital_dynamics/timeline/activity_status_state_spec",
       "orbital_dynamics/timeline/dependency_impact_summary_spec",
       "orbital_dynamics/timeline/diff_report_spec",
       "orbital_dynamics/timeline/diff_summary_spec",
       "orbital_dynamics/timeline/integrity_report_spec",
       "orbital_dynamics/timeline/lifecycle_state_summary_spec",
       "orbital_dynamics/timeline/operational_timeline_report_spec",
       "orbital_dynamics/timeline/preservation_report_spec",
       "orbital_dynamics/timeline/preservation_status_spec",
       "orbital_dynamics/timeline/publication_summary_spec",
       "orbital_dynamics/timeline/revision_spec",
       "orbital_dynamics/timeline/transition_application_report_spec",
       "orbital_dynamics/timeline/transition_application_summary_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog, [paths: ["orbital_dynamics/planning/artifact_catalog"]]},
  # Policy export mix task.
  {:tasks, [paths: ["mix"]]}
]
