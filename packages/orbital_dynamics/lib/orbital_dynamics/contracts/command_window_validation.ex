defmodule OrbitalDynamics.Contracts.CommandWindowValidation do
  @moduledoc false

  # The report contract is the spec `Orbital.Contacts.ContactPlanning.CommandWindow.ReportSpec`;
  # these helpers let other artifacts' hand validators check an embedded report through the
  # catalogue. (Shared with the campaign validators until C5b/C5f/C6 convert them.)

  alias Orbital.Artifact.Catalog
  alias Orbital.Artifact.PrimitiveValidation

  @command_window_report "command_window_report.v2"

  def validate_report(issues, path, report),
    do: Catalog.validate_embedded(issues, path, @command_window_report, report)

  def validate_optional_report(issues, nil), do: issues

  def validate_optional_report(issues, %{} = report) do
    validate_report(issues, "$.command_window_report", report)
  end

  def validate_optional_report(issues, _report) do
    [PrimitiveValidation.error("$.command_window_report", "must be an object") | issues]
  end

  def validate_optional_report_at_path(issues, _path, nil), do: issues

  def validate_optional_report_at_path(issues, path, %{} = report),
    do: validate_report(issues, path, report)

  def validate_optional_report_at_path(issues, path, _report),
    do: [PrimitiveValidation.error(path, "must be an object") | issues]
end
