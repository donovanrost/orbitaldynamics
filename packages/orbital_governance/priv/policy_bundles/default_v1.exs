%{
  "approval_policy" => %{
    "action_rules" => [],
    "auto_approvable_approval_count_limit" => 0,
    "auto_approvable_risk_limit" => 0,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink"],
    "operator_review_risk_limit" => 3
  },
  "description" => "Default artifact-only branch approval fallback policy.",
  "id" => "default_v1",
  "schema_contract" => "policy_bundle.v2"
}
