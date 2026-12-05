defmodule OrbitalDynamics.Schema.ContactPlanningPropertyRouter do
  @moduledoc false

  import OrbitalDynamics.Schema.JsonSchemaPropertySupport,
    only: [context_value: 2, fallback: 4, provider: 3]

  def property(field, "contact_intent.v1" = contract_name, contract, context) do
    OrbitalDynamics.Schema.ContactPlanningPropertyDispatch.intent(
      field,
      contract_name,
      contract,
      fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end,
      {fn -> provider(context, :approval_requirement_json_schema, []) end,
       fn -> provider(context, :policy_decision_rule_match_json_schema, []) end,
       fn -> provider(context, :policy_decision_json_schema, []) end,
       fn -> provider(context, :contact_intent_model_limits, []) end,
       fn -> provider(context, :timeline_integrity_issue_types, []) end}
    )
  end

  def property(field, "contact_intent_summary.v1" = contract_name, contract, context) do
    OrbitalDynamics.Schema.ContactPlanningPropertyDispatch.summary(
      field,
      contract_name,
      contract,
      fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end,
      {"contact_intent_summary.v1", context_value(context, :stable_id_pattern),
       fn -> provider(context, :contact_intent_model_limits, []) end,
       fn -> provider(context, :contact_intent_summary_assumptions_json_schema, []) end}
    )
  end
end
