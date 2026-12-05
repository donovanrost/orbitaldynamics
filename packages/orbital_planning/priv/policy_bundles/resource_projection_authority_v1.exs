%{
  "approval_policy" => %{
    "action_rules" => [
      %{
        "activity_types" => ["resource_projection"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "resource_planner",
        "id" => "missing_resource_trust_boundary_review",
        "reason" => "resource projection inputs without declared trust boundaries require review",
        "required_authority" => "resource_model_authority",
        "resource_trust_boundary_statuses" => ["missing"],
        "sla_s" => 1800
      },
      %{
        "activity_types" => ["resource_projection"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "resource_planner",
        "id" => "unknown_resource_source_quality_review",
        "reason" => "resource projection inputs with uncertain source quality require review",
        "required_authority" => "resource_model_authority",
        "resource_source_qualities" => ["unknown", "adapter_inferred"],
        "sla_s" => 1800
      },
      %{
        "activity_types" => ["resource_projection"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "resource_planner",
        "id" => "resource_pressure_review",
        "reason" => "resource projection pressure requires resource-planning authority review",
        "required_authority" => "resource_model_authority",
        "resource_pressure_types" => ["storage_overflow", "downlink_shortfall",
         "battery_depletion", "thermal_margin_below_limit", "payload_unavailable",
         "spacecraft_degraded_payload_unavailable", "antenna_unavailable"],
        "sla_s" => 1200
      },
      %{
        "actions" => ["review_invalid_resource_projection_input"],
        "activity_types" => ["resource_projection_invalid_activity"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "resource_planning",
        "escalation_role" => "resource_planner",
        "id" => "invalid_resource_projection_activity_input_review",
        "reason" => "invalid resource-projection activity inputs require resource review",
        "required_authority" => "resource_model_authority",
        "sla_s" => 1200
      },
      %{
        "actions" => ["review_invalid_resource_projection_summary"],
        "activity_types" => ["resource_projection_invalid_summary"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "resource_planning",
        "escalation_role" => "resource_planner",
        "id" => "invalid_resource_projection_summary_input_review",
        "reason" => "invalid resource-projection summary inputs require resource review",
        "required_authority" => "resource_model_authority",
        "sla_s" => 1200
      },
      %{
        "activity_types" => ["resource_projection"],
        "classification" => "blocked_by_policy",
        "escalation_level" => "flight_director",
        "escalation_queue" => "mission_operations",
        "escalation_role" => "flight_director",
        "id" => "combined_resource_pressure_director_block",
        "reason" => "combined storage and downlink pressure requires flight-director review before promotion",
        "required_authority" => "flight_director",
        "resource_pressure_statuses" => ["storage_and_downlink_pressure"],
        "sla_s" => 600
      },
      %{
        "activity_types" => ["resource_projection"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "resource_planner",
        "first_resource_pressure_kinds" => ["storage_overflow"],
        "id" => "first_storage_pressure_review",
        "reason" => "storage is the first projected resource pressure event",
        "required_authority" => "resource_model_authority",
        "sla_s" => 1200
      }
    ],
    "auto_approvable_approval_count_limit" => 0,
    "auto_approvable_risk_limit" => 0,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink"],
    "operator_review_risk_limit" => 2
  },
  "description" => "Classify resource projection pressure, source-quality, and trust-boundary review evidence.",
  "id" => "resource_projection_authority_v1",
  "schema_contract" => "policy_bundle.v1"
}
