defmodule OrbitalDynamics.HandoffManifest.ContactContentionImport do
  @moduledoc false

  alias OrbitalDynamics.HandoffManifest.ReviewPackageImport

  alias OrbitalDynamics.HandoffManifest.JsonNormalization
  alias OrbitalDynamics.OperatorReview

  def from_contact_contention_report(report, opts) do
    from_review_report(
      report,
      opts,
      &(Map.get(&1, "operator_review_package") ||
          OperatorReview.from_contact_contention_report(&1)),
      "contact_contention_report.v1",
      "contact_contention_report"
    )
  end

  def from_contact_contention_resolution_report(report, opts) do
    from_review_report(
      report,
      opts,
      &(Map.get(&1, "operator_review_package") ||
          OperatorReview.from_contact_contention_resolution_report(&1)),
      "contact_contention_resolution_report.v1",
      "contact_contention_resolution_report"
    )
  end

  defp from_review_report(report, opts, review_package, source_type, fallback) do
    report = JsonNormalization.stringify_keys(report)
    source_id = Keyword.get(opts, :source_artifact_id, report["id"] || fallback)

    ReviewPackageImport.from_review_report(review_package.(report), opts, source_type, source_id)
  end
end
