defmodule Orbital.Contacts.ContactPlanning.LinkCapacity.Checks do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  @report_contract "link_capacity_report.v2"
  @summary_contract "link_capacity_summary.v2"
  @relay_data_path_summary "relay_data_path_summary.v1"

  def validate_report(issues, path, report),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, @report_contract, report)

  def validate_summary(issues, path, summary),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, @summary_contract, summary)

  @doc "Cross-field checks of the spec `semantic_checks/2` callbacks (derived checks already ran)."
  def report_semantics(issues, path, report),
    do: Orbital.Contacts.Contracts.LinkCapacityReportContracts.validate(issues, path, report)

  def summary_semantics(issues, path, summary),
    do:
      Orbital.Contacts.Contracts.LinkCapacitySummaryContracts.validate_summary(
        issues,
        path,
        summary
      )

  def validate_relay_data_path_summary(issues, path, summary),
    do:
      Orbital.Artifact.Catalog.validate_embedded(
        issues,
        path,
        @relay_data_path_summary,
        summary
      )

  def validate_optional_report(issues, nil), do: issues

  def validate_optional_report(issues, %{} = report),
    do: validate_report([], "$", report) ++ issues

  def validate_optional_report(issues, _report),
    do: [error("$.link_capacity_report", "must be an object") | issues]

  def validate_optional_report_at(issues, _path, nil), do: issues

  def validate_optional_report_at(issues, path, %{} = report),
    do: validate_report(issues, path, report)

  def validate_optional_report_at(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_summary_at(issues, _path, nil), do: issues

  def validate_optional_summary_at(issues, path, %{} = summary),
    do: validate_summary(issues, path, summary)

  def validate_optional_summary_at(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_relay_data_path_summary_at(issues, _path, nil), do: issues

  def validate_optional_relay_data_path_summary_at(issues, path, %{} = summary),
    do: validate_relay_data_path_summary(issues, path, summary)

  def validate_optional_relay_data_path_summary_at(issues, path, _summary),
    do: [error(path, "must be an object") | issues]
end
