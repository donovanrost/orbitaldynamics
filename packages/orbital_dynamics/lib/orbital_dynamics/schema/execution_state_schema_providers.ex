defmodule OrbitalDynamics.Schema.ExecutionStateSchemaProviders do
  @moduledoc false

  def build(stable_id_pattern, opts) when is_binary(stable_id_pattern) and is_list(opts) do
    dependencies = Map.new(opts)

    %{
      {:plan_delta_json_schema, 0} => fn ->
        OrbitalDynamics.Schema.CampaignRepairJsonSchema.plan_delta_from_deps(
          stable_id_pattern: stable_id_pattern,
          planned_activity_schema: Map.fetch!(dependencies, :planned_activity_schema),
          realized_activity_schema: Map.fetch!(dependencies, :realized_activity_schema),
          timeline_link_schema: Map.fetch!(dependencies, :timeline_link_schema),
          activity_context_schema: Map.fetch!(dependencies, :activity_context_schema)
        )
      end
    }
  end
end
