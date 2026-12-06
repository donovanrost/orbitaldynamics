defmodule Orbital.Resources.ResourceProjection.ReportSpec.Checks do
  @moduledoc """
  Checks of `resource_projection_report.v2` beyond the shapes `ResourceProjection.ReportSpec`
  derives: assumptions, input rows, projected resource rows and the count/index consistency.
  """

  import Orbital.Artifact.CollectionValidation,
    only: [validate_optional_rows: 4, validate_rows: 4]

  def validate(issues, path, report) do
    issues
    |> Orbital.Resources.Contracts.ResourceProjectionAssumptionsContracts.validate_subsystem_model_assumptions(
      path,
      report
    )
    |> validate_optional_rows(
      path <> ".invalid_resource_summary_inputs",
      Map.get(report, "invalid_resource_summary_inputs"),
      &Orbital.Resources.Contracts.InvalidInputChecks.validate/3
    )
    |> validate_optional_rows(
      path <> ".invalid_activity_inputs",
      Map.get(report, "invalid_activity_inputs"),
      &Orbital.Resources.Contracts.InvalidInputChecks.validate/3
    )
    |> validate_rows(
      path <> ".projected_resources",
      Map.get(report, "projected_resources", []),
      &Orbital.Resources.Contracts.ResourceProjectionRowContracts.validate/3
    )
    |> Orbital.Resources.Contracts.ResourceProjectionReportCountContracts.validate(path, report)
  end
end
