defmodule OrbitalDynamics.Schema.CampaignArtifactPropertyRouter do
  @moduledoc false

  import OrbitalDynamics.Schema.JsonSchemaPropertySupport,
    only: [context_value: 2, fallback: 4, provider: 3]

  def property(
        field,
        "campaign_plan.v1" = contract_name,
        contract,
        context,
        _property_fun
      ) do
    OrbitalDynamics.Schema.CampaignArtifactPropertyDispatch.campaign_plan(
      field,
      contract_name,
      contract,
      fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end,
      {fn -> provider(context, :proposed_contact_row_json_schema, []) end,
       fn -> provider(context, :campaign_activity_json_schema, []) end,
       fn -> provider(context, :contact_intent_row_json_schema, []) end,
       fn -> provider(context, :ranked_timeline_json_schema, []) end,
       fn ->
         OrbitalDynamics.Schema.CampaignPlanJsonSchema.target_commitment_from_context(
           context_value(context, :stable_id_pattern)
         )
       end}
    )
  end
end
