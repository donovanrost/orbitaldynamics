%{
  "approval_policy" => %{
    "action_rules" => [
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "flight_dynamics",
        "escalation_queue" => "flight_dynamics",
        "escalation_role" => "maneuver_authority",
        "id" => "maneuver_timing_authority_review",
        "reason" => "maneuver timing changes require maneuver authority review",
        "required_authority" => "maneuver_authority",
        "requirement_types" => ["maneuver_timing_change", "maneuver_authority_review"],
        "sla_s" => 1800
      },
      %{
        "activity_types" => ["impulsive_burn"],
        "classification" => "operator_review_required",
        "escalation_level" => "flight_dynamics",
        "escalation_queue" => "flight_dynamics",
        "escalation_role" => "maneuver_authority",
        "id" => "impulsive_burn_authority_review",
        "reason" => "impulsive burns require maneuver authority review",
        "required_authority" => "maneuver_authority",
        "sla_s" => 1800
      },
      %{
        "actions" => ["review_invalid_maneuver_recommendation"],
        "classification" => "operator_review_required",
        "escalation_level" => "flight_dynamics",
        "escalation_queue" => "flight_dynamics",
        "escalation_role" => "maneuver_authority",
        "id" => "invalid_maneuver_recommendation_review",
        "reason" => "invalid maneuver recommendations require maneuver authority review",
        "required_authority" => "maneuver_authority",
        "sla_s" => 1200
      },
      %{
        "activity_types" => ["impulsive_burn"],
        "classification" => "operator_review_required",
        "escalation_level" => "flight_dynamics",
        "escalation_queue" => "flight_dynamics",
        "escalation_role" => "maneuver_authority",
        "id" => "maneuver_result_failure_review",
        "maneuver_results" => ["rejected", "failed", "failure", "timeout", "timed_out", "aborted",
         "error"],
        "reason" => "failed maneuver-result evidence requires maneuver authority review",
        "required_authority" => "maneuver_authority",
        "sla_s" => 1200
      }
    ],
    "auto_approvable_approval_count_limit" => 0,
    "auto_approvable_risk_limit" => 0,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink"],
    "operator_review_risk_limit" => 2
  },
  "description" => "Require maneuver authority review for maneuver timing, invalid recommendations, and impulsive-burn approval boundaries.",
  "id" => "maneuver_authority_v1",
  "schema_contract" => "policy_bundle.v1"
}
