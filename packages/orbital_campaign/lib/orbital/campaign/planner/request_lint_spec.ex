defmodule Orbital.Campaign.Planner.RequestLintSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_request_lint.v1",
    family: "campaign_request_lint",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :validation_mode, :string, required: true, const: "campaign_request_lint"

  field :semantic_validator, :string,
    required: true,
    const: "campaign_planner.request_validation_report"

  field :lint_task, :string, required: true
  field :type, enum(["repair", "strategy"]), required: true
  field :status, enum(["pass", "fail"]), required: true
  field :error_count, :integer, required: true, min: 0

  field :errors, list_of(:object), required: true do
    field :severity, enum(["error", "warning"]), required: true
    field :path, :string, required: true
    field :message, :string, required: true
    field :remediation, :string
    field :schema_contract, :string
    field :artifact_path, :string
  end

  field :request, :object, required: true do
    field :path, :string, required: true
    field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
  end

  field :source_plan, :object do
    field :schema_contract, :string, required: true
    field :status, enum(["pass", "fail"]), required: true
    field :path, :string, required: true
    field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
    field :artifact_key, :string
    field :plan_id, :stable_id
    field :requested_path, :string
    field :source, :string
  end

  import Orbital.Artifact.PrimitiveValidation,
    only: [expect_field_equals: 5, expect_field_equals: 6]

  # Cross-field checks only; types, required fields, enums and constants are derived above.
  def semantic_checks(report, path) do
    []
    |> expect_field_equals(path, report, "error_count", length(Map.get(report, "errors", [])))
    |> validate_status(path, report)
  end

  defp validate_status(issues, path, %{"error_count" => 0} = report),
    do:
      expect_field_equals(
        issues,
        path,
        report,
        "status",
        "pass",
        "must be pass when error_count is zero"
      )

  defp validate_status(issues, path, %{"error_count" => count} = report) when count > 0,
    do:
      expect_field_equals(
        issues,
        path,
        report,
        "status",
        "fail",
        "must be fail when error_count is positive"
      )

  defp validate_status(issues, _path, _report), do: issues
end
