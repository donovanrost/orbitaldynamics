defmodule OrbitalDynamics.Schema.ExecutionArtifactPropertyRouter do
  @moduledoc false

  import OrbitalDynamics.Schema.JsonSchemaPropertySupport,
    only: [context_value: 2, fallback: 4, provider: 3]

  def property(field, "maneuver_recommendation.v1" = contract_name, contract, context) do
    OrbitalDynamics.Schema.ManeuverArtifactPropertyDispatch.recommendation(
      field,
      contract_name,
      contract,
      fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end,
      {"maneuver_recommendation.v1", context_value(context, :stable_id_pattern),
       &OrbitalDynamics.Contracts.CommonJsonSchema.numeric_triplet/0,
       fn -> provider(context, :maneuver_recommendation_model_limits, []) end}
    )
  end
end
