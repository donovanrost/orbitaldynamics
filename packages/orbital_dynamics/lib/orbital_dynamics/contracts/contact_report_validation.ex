defmodule OrbitalDynamics.Contracts.ContactReportValidation do
  @moduledoc false

  import OrbitalDynamics.Artifact.PrimitiveValidation, only: [error: 2, require_fields: 4]

  def validate_filter_artifact(issues, path, artifact) do
    issues
    |> require_fields(path, artifact, required_fields("contact_filter_report.v1"))
    |> validate_filter_report(path, artifact)
  end

  def validate_contention_artifact(issues, path, artifact) do
    OrbitalDynamics.Contracts.ContactContentionReportContracts.validate_report(
      issues,
      path,
      artifact
    )
  end

  def validate_contention_resolution_artifact(issues, path, artifact) do
    OrbitalDynamics.Contracts.ContactContentionReportContracts.validate_resolution_report(
      issues,
      path,
      artifact
    )
  end

  def validate_contention_resolution_summary_artifact(issues, path, artifact) do
    issues
    |> require_fields(
      path,
      artifact,
      required_fields("contact_contention_resolution_summary.v1")
    )
    |> OrbitalDynamics.Contracts.ContactContentionResolutionSummaryContracts.validate(
      path,
      artifact,
      OrbitalDynamics.Contracts.ContactContentionCapabilityContext.contact_contention_report_model_limits(),
      &OrbitalDynamics.Contracts.ContactContentionReportContracts.validate_resolution_policy/3
    )
  end

  def validate_optional_filter_report(issues, report),
    do: validate_optional_filter_report(issues, "$.contact_filter_report", report)

  def validate_optional_filter_report(issues, _path, nil), do: issues

  def validate_optional_filter_report(issues, path, %{} = report),
    do: validate_filter_report(issues, path, report)

  def validate_optional_filter_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_filter_report(issues, path, report) do
    OrbitalDynamics.Contracts.ContactFilterReportContracts.validate(
      issues,
      path,
      report,
      &OrbitalDynamics.Contracts.ResourceValidation.validate_suppressed_candidate/3
    )
  end

  def validate_optional_contention_report(issues, report),
    do: validate_optional_contention_report(issues, "$.contact_contention_report", report)

  def validate_optional_contention_report(issues, _path, nil), do: issues

  def validate_optional_contention_report(issues, path, %{} = report) do
    OrbitalDynamics.Contracts.ContactContentionReportContracts.validate_report(
      issues,
      path,
      report
    )
  end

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

  def validate_optional_contention_resolution_report(issues, path, %{} = report) do
    OrbitalDynamics.Contracts.ContactContentionReportContracts.validate_resolution_report(
      issues,
      path,
      report
    )
  end

  def validate_optional_contention_resolution_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_contention_resolution_summary(issues, _path, nil), do: issues

  def validate_optional_contention_resolution_summary(issues, path, %{} = summary),
    do: validate_contention_resolution_summary_artifact(issues, path, summary)

  def validate_optional_contention_resolution_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  defp required_fields(contract_name) do
    [
      OrbitalDynamics.Contracts.ContactFilterRegistryContracts,
      OrbitalDynamics.Contracts.ContactContentionRegistryContracts
    ]
    |> Enum.reduce(%{}, &Map.merge(&2, &1.contracts()))
    |> OrbitalDynamics.Contracts.Registry.fetch!(contract_name)
    |> Map.fetch!("required_fields")
  end
end
