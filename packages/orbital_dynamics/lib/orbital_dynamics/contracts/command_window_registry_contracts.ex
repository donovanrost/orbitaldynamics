defmodule OrbitalDynamics.Contracts.CommandWindowRegistryContracts do
  @moduledoc false

  @behaviour OrbitalDynamics.Artifact.Contract

  alias OrbitalDynamics.Contracts.CommandWindowValidation

  @impl true
  def contracts do
    %{
      "command_window_report.v1" => %{
        "schema_contract" => "command_window_report.v1",
        "artifact_family" => "command_window_report",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "model",
          "source",
          "window_count",
          "command_count",
          "tracking_count",
          "uplink_count",
          "health_check_count",
          "review_required_count",
          "source_window_lineage_count",
          "rows",
          "assumptions"
        ],
        "optional_fields" => [
          "model_limits",
          "activity_ids_by_window_type",
          "review_activity_ids_by_required_operator_action"
        ],
        "nested_contracts" => ["operational_timeline_report.v1"]
      }
    }
  end

  @impl true
  def validate_contract("command_window_report.v1", _contract, artifact) do
    CommandWindowValidation.validate_report([], "$", artifact)
  end
end
