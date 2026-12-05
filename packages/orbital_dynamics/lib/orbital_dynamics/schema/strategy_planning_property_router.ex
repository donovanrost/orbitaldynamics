defmodule OrbitalDynamics.Schema.StrategyPlanningPropertyRouter do
  @moduledoc false

  import OrbitalDynamics.Schema.JsonSchemaPropertySupport,
    only: [context_value: 2, fallback: 4, provider: 3]

  def property(field, contract_name, contract, context)
      when contract_name in [
             "environment_model_capability.v1",
             "environment_provider_capability.v1"
           ] do
    OrbitalDynamics.Schema.ModelCapabilityPropertyDispatch.property(
      field,
      contract_name,
      contract,
      contracts: %{
        environment_model: "environment_model_capability.v1",
        environment_provider: "environment_provider_capability.v1",
        subsystem_model: "subsystem_model_capability.v1"
      },
      stable_id_pattern: context_value(context, :stable_id_pattern),
      validation_level_schema: &OrbitalDynamics.Schema.ValidationJsonSchema.validation_level/0,
      default_property: fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end
    )
  end

  def property(field, "maneuver_review_report.v1" = contract_name, contract, context) do
    OrbitalDynamics.Schema.ManeuverArtifactPropertyDispatch.review(
      field,
      contract_name,
      contract,
      fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end,
      {fn -> provider(context, :maneuver_review_row_json_schema, []) end,
       context_value(context, :stable_id_pattern),
       fn -> provider(context, :maneuver_review_report_model_limits, []) end}
    )
  end

  def property(field, "planned_activity.v1", contract, context) do
    OrbitalDynamics.Schema.PlannedActivityJsonSchema.dispatch_property(field, contract,
      focused_property:
        OrbitalDynamics.Schema.PlannedActivityJsonSchema.property_fun_from_context(
          cadence_import_schema:
            provider(context, :cadence_import_json_schema, ["planned_activity.v1"]),
          source_window_schema:
            provider(context, :candidate_activity_source_window_json_schema, []),
          stable_id_pattern: context_value(context, :stable_id_pattern),
          timeline_identity_schema: provider(context, :timeline_identity_json_schema, [])
        ),
      execution_uncertainty_schema: fn ->
        provider(context, :execution_uncertainty_json_schema, [])
      end,
      number_or_string_schema: &OrbitalDynamics.Contracts.CommonJsonSchema.number_or_string/0,
      default_property: fn field, contract ->
        fallback(field, "planned_activity.v1", contract, context)
      end
    )
  end
end
