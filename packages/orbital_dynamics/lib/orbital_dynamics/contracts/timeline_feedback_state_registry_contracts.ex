defmodule OrbitalDynamics.Contracts.TimelineFeedbackStateRegistryContracts do
  @moduledoc false

  @behaviour Orbital.Artifact.Contract

  alias OrbitalDynamics.Contracts.TimelineFeedbackReportValidation

  @impl true
  def contracts do
    %{
      "timeline_feedback_report.v1" => %{
        "schema_contract" => "timeline_feedback_report.v1",
        "artifact_family" => "timeline_feedback_report",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "model",
          "planned_count",
          "realized_count",
          "row_count",
          "status_counts",
          "rows",
          "assumptions"
        ],
        "optional_fields" => [
          "ambiguous_timeline_feedback_count",
          "ambiguous_timeline_match_count",
          "cadence_import_manifest",
          "cadence_import_status_counts",
          "duplicate_realized_feedback_count",
          "duplicate_realized_match_count",
          "execution_uncertainty_declared_count",
          "execution_uncertainty_missing_count",
          "feedback_kind_counts",
          "match_strategy_counts",
          "model_limits",
          "operational_feedback",
          "operational_feedback_excluded_count",
          "operational_feedback_provenance",
          "operator_review_package",
          "planned_protection_decision_counts"
        ],
        "nested_contracts" => ["realized_activity.v1", "operator_review_package.v1"]
      }
    }
  end

  @impl true
  def validate_contract("timeline_feedback_report.v1", _contract, artifact) do
    TimelineFeedbackReportValidation.validate([], "$", artifact)
  end
end
