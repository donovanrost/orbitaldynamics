defmodule OrbitalDynamics.Contracts.ObjectiveAnalysisRegistryContracts do
  @moduledoc false

  @behaviour Orbital.Artifact.Contract

  alias OrbitalDynamics.Contracts.CampaignDecisionSupportValidation

  @impl true
  def contracts do
    %{
      "objective_tradeoff_report.v1" => %{
        "schema_contract" => "objective_tradeoff_report.v1",
        "artifact_family" => "objective_tradeoff_report",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "model",
          "objective",
          "ranking_count",
          "score_term_keys",
          "tradeoffs",
          "assumptions"
        ],
        "optional_fields" => ["model_limits", "policy"],
        "nested_contracts" => []
      },
      "objective_satisfaction_report.v1" => %{
        "schema_contract" => "objective_satisfaction_report.v1",
        "artifact_family" => "objective_satisfaction_report",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "model",
          "source",
          "objective_count",
          "rows",
          "assumptions"
        ],
        "optional_fields" => ["model_limits"],
        "nested_contracts" => []
      }
    }
  end

  @impl true
  def validate_contract("objective_tradeoff_report.v1", _contract, artifact) do
    CampaignDecisionSupportValidation.validate_objective_tradeoff_report([], "$", artifact)
  end

  def validate_contract("objective_satisfaction_report.v1", _contract, artifact) do
    CampaignDecisionSupportValidation.validate_objective_satisfaction_report([], "$", artifact)
  end
end
