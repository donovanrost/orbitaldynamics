defmodule Orbital.Review.HandoffManifest.ValidationReadinessImport do
  @moduledoc false

  alias Orbital.Review.HandoffManifest.ReviewPackageImport

  alias Orbital.Review.{
    Families.Support.JsonNormalization,
    HandoffManifest.SourceIdentifierPolicy
  }

  alias Orbital.Review.OperatorReview

  def from_schema_validation_report(report, opts) do
    from_review_report(
      report,
      opts,
      &OperatorReview.from_schema_validation_report/1,
      "schema_validation_report.v1",
      &SourceIdentifierPolicy.schema_validation_report/1
    )
  end

  def from_schema_validation_batch_report(report, opts) do
    from_review_report(
      report,
      opts,
      &OperatorReview.from_schema_validation_batch_report/1,
      "schema_validation_batch_report.v1",
      &SourceIdentifierPolicy.schema_validation_batch_report/1
    )
  end

  def from_execution_report(report, opts) do
    from_review_report(
      report,
      opts,
      &OperatorReview.from_execution_report/1,
      "execution_report.v1",
      &SourceIdentifierPolicy.execution_report/1
    )
  end

  def from_operational_readiness_report(report, opts) do
    from_review_report(
      report,
      opts,
      &OperatorReview.from_operational_readiness_report/1,
      "operational_readiness_report.v2",
      &(&1["report_id"] || "operational_readiness_report")
    )
  end

  def from_quality_gate_report(report, opts) do
    from_review_report(
      report,
      opts,
      &OperatorReview.from_quality_gate_report/1,
      "quality_gate_report.v2",
      &(&1["report_id"] || "quality_gate_report")
    )
  end

  defp from_review_report(report, opts, review, source_type, source_id) do
    report = JsonNormalization.stringify_keys(report)
    selected_source_id = Keyword.get(opts, :source_artifact_id, source_id.(report))

    ReviewPackageImport.from_review_report(review.(report), opts, source_type, selected_source_id)
  end
end
