defmodule OrbitalDynamics.Contracts.LintRegistryContracts do
  @moduledoc false

  @behaviour OrbitalDynamics.Artifact.Contract

  alias OrbitalDynamics.Contracts.SchemaOperationsValidation

  @impl true
  def contracts do
    %{
      "campaign_request_lint.v1" => %{
        "schema_contract" => "campaign_request_lint.v1",
        "artifact_family" => "campaign_request_lint",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "validation_mode",
          "semantic_validator",
          "lint_task",
          "type",
          "status",
          "error_count",
          "errors",
          "request"
        ],
        "optional_fields" => ["source_plan"],
        "nested_contracts" => []
      },
      "study_manifest_lint.v1" => %{
        "schema_contract" => "study_manifest_lint.v1",
        "artifact_family" => "study_manifest_lint",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "schema_version",
          "schema_id",
          "manifest_schema_contract",
          "manifest_schema_id",
          "validation_mode",
          "semantic_validator",
          "lint_task",
          "schema_export_command",
          "supported",
          "manifest",
          "status",
          "error_count",
          "warning_count",
          "errors",
          "warnings"
        ],
        "optional_fields" => ["study_id", "scenario_count", "outputs"],
        "nested_contracts" => []
      }
    }
  end

  @impl true
  def validate_contract("campaign_request_lint.v1", _contract, artifact) do
    SchemaOperationsValidation.validate([], "$", artifact, "campaign_request_lint.v1")
  end

  def validate_contract("study_manifest_lint.v1", _contract, artifact) do
    SchemaOperationsValidation.validate([], "$", artifact, "study_manifest_lint.v1")
  end
end
