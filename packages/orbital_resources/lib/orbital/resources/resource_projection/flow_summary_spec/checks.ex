defmodule Orbital.Resources.ResourceProjection.FlowSummarySpec.Checks do
  @moduledoc """
  Checks of `resource_projection_flow_summary.v2` beyond the shapes `ResourceProjection.FlowSummarySpec`
  derives: assumptions, projected resource and flow rows, and count consistency.
  """

  import Orbital.Artifact.CollectionValidation,
    only: [validate_rows: 4, validate_string_list_map: 4]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      validate_non_negative_integer_count_map: 3,
      validate_number_array_map: 3
    ]

  def validate(issues, path, summary) do
    issues
    |> validate_non_negative_integer_count_map(
      path <> ".ignored_activity_reason_counts",
      Map.get(summary, "ignored_activity_reason_counts")
    )
    |> validate_string_list_map(
      path,
      summary,
      "resource_pressure_station_calendar_directions_by_type"
    )
    |> validate_number_array_map(
      path <> ".resource_pressure_capacity_fractions_by_type",
      Map.get(summary, "resource_pressure_capacity_fractions_by_type")
    )
    |> Orbital.Resources.Contracts.ResourceProjectionAssumptionsContracts.validate_subsystem_model_assumptions(
      path,
      summary
    )
    |> validate_rows(
      "#{path}.projected_resources",
      Map.get(summary, "projected_resources", []),
      &Orbital.Resources.Contracts.ResourceProjectionFlowProjectedResourceContracts.validate/3
    )
    |> validate_rows(
      "#{path}.activity_resource_flow",
      Map.get(summary, "activity_resource_flow", []),
      &Orbital.Resources.Contracts.ResourceProjectionFlowRowContracts.validate/3
    )
    |> Orbital.Resources.Contracts.ResourceProjectionFlowSummaryCountContracts.validate(
      path,
      summary
    )
  end
end
