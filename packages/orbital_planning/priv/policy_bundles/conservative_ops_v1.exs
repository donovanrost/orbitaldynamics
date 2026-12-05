%{
  "approval_policy" => %{
    "action_rules" => [
      %{
        "classification" => "blocked_by_policy",
        "id" => "resource_pressure_block",
        "reason" => "resource projection pressure exceeds declared planning capacity",
        "risk_types" => ["storage_overflow", "downlink_shortfall", "battery_depletion",
         "spacecraft_unavailable"]
      },
      %{
        "actions" => ["approve_moved_contact", "approve_reassigned_observation",
         "approve_delayed_maneuver", "approve_strategic_addition", "cancel"],
        "classification" => "operator_review_required",
        "id" => "all_requirements_review",
        "reason" => "conservative operations bundle requires explicit review"
      }
    ],
    "auto_approvable_approval_count_limit" => 0,
    "auto_approvable_risk_limit" => 0,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink",
     "fuel_margin_low", "downlink_capacity_low", "storage_overflow", "downlink_shortfall",
     "battery_depletion", "spacecraft_unavailable"],
    "operator_review_risk_limit" => 0
  },
  "description" => "Block high-risk resource and downlink branches; review all approval requirements.",
  "id" => "conservative_ops_v1",
  "schema_contract" => "policy_bundle.v1"
}
