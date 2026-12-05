%{
  "approval_policy" => %{
    "action_rules" => [
      %{
        "activity_types" => ["observe"],
        "classification" => "blocked_by_policy",
        "degraded" => true,
        "id" => "degraded_payload_observation_block",
        "reason" => "degraded spacecraft cannot accept payload observation changes"
      },
      %{
        "activity_types" => ["observe"],
        "classification" => "blocked_by_policy",
        "id" => "payload_unavailable_observation_block",
        "payload_available" => false,
        "reason" => "payload-unavailable spacecraft cannot accept observation changes"
      },
      %{
        "activity_types" => ["downlink", "contact", "planned_contact", "tracking"],
        "antenna_available" => false,
        "classification" => "blocked_by_policy",
        "id" => "antenna_unavailable_contact_block",
        "reason" => "antenna-unavailable spacecraft cannot accept contact changes"
      },
      %{
        "actions" => ["review_invalid_resource_filter_input"],
        "activity_types" => ["invalid_candidate_input"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "resource_planning",
        "escalation_role" => "resource_planner",
        "id" => "invalid_resource_filter_candidate_input_review",
        "reason" => "invalid resource-filter candidate inputs require resource review",
        "required_authority" => "resource_model_authority",
        "sla_s" => 1200
      },
      %{
        "actions" => ["review_invalid_resource_filter_summary"],
        "activity_types" => ["resource_filter_invalid_summary"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "resource_planning",
        "escalation_role" => "resource_planner",
        "id" => "invalid_resource_filter_summary_input_review",
        "reason" => "invalid resource-filter summary inputs require resource review",
        "required_authority" => "resource_model_authority",
        "sla_s" => 1200
      },
      %{
        "activity_types" => ["command", "health_check"],
        "classification" => "auto_approvable",
        "degraded" => true,
        "id" => "degraded_command_health_exemption",
        "reason" => "command and health-review activities remain allowed in degraded mode",
        "requirement_types" => ["command_review", "health_check_review"]
      }
    ],
    "auto_approvable_approval_count_limit" => 2,
    "auto_approvable_risk_limit" => 1,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink"],
    "operator_review_risk_limit" => 3
  },
  "description" => "Block degraded-spacecraft payload activity while preserving command and health-review exemptions.",
  "id" => "degraded_payload_guard_v1",
  "schema_contract" => "policy_bundle.v1"
}
