defmodule OrbitalDynamics.Contracts.LintRegistryContracts do
  @moduledoc false

  @behaviour Orbital.Artifact.Contract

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
      }
    }
  end

  @impl true
  def validate_contract("campaign_request_lint.v1", _contract, artifact) do
    SchemaOperationsValidation.validate([], "$", artifact, "campaign_request_lint.v1")
  end
end
