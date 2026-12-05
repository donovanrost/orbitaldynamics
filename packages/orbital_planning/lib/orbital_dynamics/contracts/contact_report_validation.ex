defmodule OrbitalDynamics.Contracts.ContactReportValidation do
  @moduledoc false

  # Entry points for the contact filter / contention artifacts used by other validators. The
  # artifacts are spec-backed; embedded validation goes through the catalogue, and the
  # `*_semantics` functions are the cross-field checks the specs call after the derived checks.

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias OrbitalDynamics.Contracts.ContactContentionCapabilityContext
  alias OrbitalDynamics.Contracts.ContactContentionReportContracts
  alias OrbitalDynamics.Contracts.ContactContentionResolutionSummaryContracts

  @report "contact_contention_report.v1"
  @resolution_report "contact_contention_resolution_report.v1"
  @resolution_summary "contact_contention_resolution_summary.v1"

  def validate_contention_artifact(issues, path, artifact),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, @report, artifact)

  def validate_contention_resolution_artifact(issues, path, artifact),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, @resolution_report, artifact)

  def validate_contention_resolution_summary_artifact(issues, path, artifact),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, @resolution_summary, artifact)

  def contention_semantics(issues, path, report),
    do: ContactContentionReportContracts.validate_report(issues, path, report)

  def contention_resolution_semantics(issues, path, report),
    do: ContactContentionReportContracts.validate_resolution_report(issues, path, report)

  def contention_resolution_summary_semantics(issues, path, summary) do
    ContactContentionResolutionSummaryContracts.validate(
      issues,
      path,
      summary,
      ContactContentionCapabilityContext.contact_contention_report_model_limits(),
      &ContactContentionReportContracts.validate_resolution_policy/3
    )
  end

  def validate_optional_filter_report(issues, report),
    do: validate_optional_filter_report(issues, "$.contact_filter_report", report)

  def validate_optional_filter_report(issues, _path, nil), do: issues

  def validate_optional_filter_report(issues, path, %{} = report),
    do: validate_filter_report(issues, path, report)

  def validate_optional_filter_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_filter_report(issues, path, report),
    do:
      Orbital.Artifact.Catalog.validate_embedded(issues, path, "contact_filter_report.v1", report)

  def validate_optional_contention_report(issues, report),
    do: validate_optional_contention_report(issues, "$.contact_contention_report", report)

  def validate_optional_contention_report(issues, _path, nil), do: issues

  def validate_optional_contention_report(issues, path, %{} = report),
    do: validate_contention_artifact(issues, path, report)

  def validate_optional_contention_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_contention_resolution_report(issues, report),
    do:
      validate_optional_contention_resolution_report(
        issues,
        "$.contact_contention_resolution_report",
        report
      )

  def validate_optional_contention_resolution_report(issues, _path, nil), do: issues

  def validate_optional_contention_resolution_report(issues, path, %{} = report),
    do: validate_contention_resolution_artifact(issues, path, report)

  def validate_optional_contention_resolution_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_contention_resolution_summary(issues, _path, nil), do: issues

  def validate_optional_contention_resolution_summary(issues, path, %{} = summary),
    do: validate_contention_resolution_summary_artifact(issues, path, summary)

  def validate_optional_contention_resolution_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]
end
