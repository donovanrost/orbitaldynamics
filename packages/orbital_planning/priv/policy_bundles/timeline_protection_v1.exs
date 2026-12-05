%{
  "approval_policy" => %{
    "action_rules" => [
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "locked_timeline_item_review",
        "locked" => true,
        "reason" => "locked timeline items require operator review before change",
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800
      },
      %{
        "approval_statuses" => ["approved", "auto_approvable"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "approved_timeline_item_review",
        "reason" => "approved timeline items require operator review before change",
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800
      },
      %{
        "classification" => "blocked_by_policy",
        "escalation_level" => "flight_director",
        "escalation_queue" => "mission_operations",
        "escalation_role" => "flight_director",
        "id" => "executed_timeline_item_block",
        "reason" => "executed timeline items cannot be changed by planner policy",
        "required_authority" => "flight_director",
        "sla_s" => 300,
        "statuses" => ["completed", "executed"]
      },
      %{
        "application_statuses" => ["source_preserved_pending_review"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "source_preserved_transition_review",
        "reason" => "preserved source timeline items require operator review before replacement",
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800,
        "transition_decisions" => ["preserve_source"]
      },
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "source_protection_decision_review",
        "reason" => "source timeline protection decisions require operator review",
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800,
        "source_protection_categories" => ["locked_or_approved"],
        "source_protection_decisions" => ["preserve", "review_change"]
      },
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "planned_protection_decision_review",
        "planned_protection_categories" => ["executed", "locked_or_approved"],
        "planned_protection_decisions" => ["preserve", "review_change"],
        "reason" => "planned timeline protection decisions require operator review",
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800
      },
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "timeline_integrity_issue_review",
        "reason" => "timeline dependency or exclusivity integrity issues require review",
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800,
        "timeline_integrity_issue_types" => ["dependency_cycle", "dependency_order_violation",
         "exclusivity_group_overlap", "exclusivity_overlap", "invalid_activity_input",
         "missing_dependency_activity", "missing_dependency_timeline"],
        "timeline_integrity_statuses" => ["review_required"]
      },
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "source_timeline_integrity_issue_review",
        "reason" => "source timeline dependency or exclusivity integrity issues require review",
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800,
        "source_timeline_integrity_issue_types" => ["dependency_cycle",
         "dependency_order_violation", "exclusivity_group_overlap", "exclusivity_overlap",
         "invalid_activity_input", "missing_dependency_activity", "missing_dependency_timeline"],
        "source_timeline_integrity_statuses" => ["review_required"]
      },
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "replacement_timeline_integrity_issue_review",
        "reason" => "replacement timeline dependency or exclusivity integrity issues require review",
        "replacement_timeline_integrity_issue_types" => ["dependency_cycle",
         "dependency_order_violation", "exclusivity_group_overlap", "exclusivity_overlap",
         "invalid_activity_input", "missing_dependency_activity", "missing_dependency_timeline"],
        "replacement_timeline_integrity_statuses" => ["review_required"],
        "required_authority" => "timeline_protection_authority",
        "sla_s" => 1800
      }
    ],
    "auto_approvable_approval_count_limit" => 0,
    "auto_approvable_risk_limit" => 0,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink"],
    "operator_review_risk_limit" => 2
  },
  "description" => "Protect locked, approved, and executed timeline items from silent replanning changes.",
  "id" => "timeline_protection_v1",
  "schema_contract" => "policy_bundle.v1"
}
