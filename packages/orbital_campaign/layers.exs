# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Producers, row builders and helpers.
  {:producers,
   [
     paths: [
       "orbital"
     ]
   ]},
  # Hand-written contract validators; they read producers.
  {:contracts,
   [
     paths: [
       "orbital/campaign/contracts"
     ]
   ]},
  # Spec check modules; they read the contract validators.
  {:spec_checks,
   [
     paths: [
       "orbital/campaign/candidate_refresh/candidate_activity_spec/checks",
       "orbital/campaign/candidate_refresh/candidate_refresh_execution_spec/checks",
       "orbital/campaign/candidate_refresh/candidate_refresh_spec/checks",
       "orbital/campaign/candidate_refresh/diff_checks",
       "orbital/campaign/candidate_refresh/freshness_report_spec/checks",
       "orbital/campaign/candidate_refresh/refresh_budget_report_spec/checks",
       "orbital/campaign/candidate_refresh/window_checks",
       "orbital/campaign/contracts/campaign_plan_spec",
       "orbital/campaign/contracts/campaign_plan_spec/checks",
       "orbital/campaign/contracts/operational_feedback_contracts",
       "orbital/campaign/contracts/source_evidence_validation",
       "orbital/campaign/contracts/timeline_feedback_report_contracts",
       "orbital/campaign/operational_readiness/checks",
       "orbital/campaign/operator_review/execution_report_spec/checks",
       "orbital/campaign/planner/constraint_report_spec/checks",
       "orbital/campaign/planner/objective_satisfaction_report_spec/checks",
       "orbital/campaign/planner/objective_tradeoff_report_spec/checks",
       "orbital/campaign/planner/optimizer_contract_spec/checks",
       "orbital/campaign/planner/plan_search_trace_spec/checks",
       "orbital/campaign/planner/realized_activity_spec/checks",
       "orbital/campaign/planner/realized_state_snapshot_spec/checks",
       "orbital/campaign/planner/score_term_report_spec/checks"
     ]
   ]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital/campaign/candidate_refresh/candidate_activity_spec",
       "orbital/campaign/candidate_refresh/candidate_diff_report_spec",
       "orbital/campaign/candidate_refresh/candidate_diff_row_spec",
       "orbital/campaign/candidate_refresh/candidate_refresh_execution_spec",
       "orbital/campaign/candidate_refresh/candidate_refresh_spec",
       "orbital/campaign/candidate_refresh/candidate_rejection_report_spec",
       "orbital/campaign/candidate_refresh/candidate_rejection_report_spec/checks",
       "orbital/campaign/candidate_refresh/freshness_report_spec",
       "orbital/campaign/candidate_refresh/refresh_budget_report_spec",
       "orbital/campaign/candidate_refresh/refreshed_window_spec",
       "orbital/campaign/candidate_refresh/remaining_horizon_spec",
       "orbital/campaign/candidate_refresh/source_window_lineage_spec",
       "orbital/campaign/contracts/realized_state_validation",
       "orbital/campaign/operational_readiness/execution_boundary_summary_spec",
       "orbital/campaign/operational_readiness/gate_summary_spec",
       "orbital/campaign/operational_readiness/import_eligibility_summary_spec",
       "orbital/campaign/operational_readiness/quality_gate_import_readiness_summary_spec",
       "orbital/campaign/operational_readiness/quality_gate_operator_training_summary_spec",
       "orbital/campaign/operational_readiness/quality_gate_schema_validation_summary_spec",
       "orbital/campaign/operational_readiness/quality_gate_summary_spec",
       "orbital/campaign/operational_readiness/quality_gate_unavailable_resource_summary_spec",
       "orbital/campaign/operational_readiness/report_spec",
       "orbital/campaign/operator_review/execution_report_spec",
       "orbital/campaign/planner/constraint_report_spec",
       "orbital/campaign/planner/objective_satisfaction_report_spec",
       "orbital/campaign/planner/objective_tradeoff_report_spec",
       "orbital/campaign/planner/optimizer_contract_spec",
       "orbital/campaign/planner/plan_search_trace_spec",
       "orbital/campaign/planner/proposed_contact_spec",
       "orbital/campaign/planner/quality_gate_report_spec",
       "orbital/campaign/planner/realized_activity_spec",
       "orbital/campaign/planner/realized_state_snapshot_spec",
       "orbital/campaign/planner/request_lint_spec",
       "orbital/campaign/planner/score_term_report_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/campaign/artifact_catalog"
     ]
   ]}
]
