%{
  "approval_policy" => %{
    "action_rules" => [
      %{
        "classification" => "operator_review_required",
        "id" => "contact_schedule_review",
        "reason" => "contact schedule changes require operator review",
        "requirement_types" => ["contact_schedule_change", "downstream_window_review"]
      },
      %{
        "classification" => "operator_review_required",
        "id" => "command_health_review",
        "reason" => "command and health-review boundaries require operator review",
        "requirement_types" => ["command_review", "health_check_review"]
      },
      %{
        "actions" => ["review_invalid_activity_input"],
        "activity_types" => ["invalid_activity_input"],
        "classification" => "operator_review_required",
        "id" => "invalid_contact_intent_input_review",
        "reason" => "invalid contact-intent inputs require operator review",
        "requirement_types" => ["operator_review"]
      }
    ],
    "auto_approvable_approval_count_limit" => 0,
    "auto_approvable_risk_limit" => 0,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink"],
    "operator_review_risk_limit" => 2
  },
  "description" => "Require operator review for contact schedule and command review boundaries.",
  "id" => "contact_command_review_v1",
  "schema_contract" => "policy_bundle.v1"
}
