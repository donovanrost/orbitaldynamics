defmodule Orbital.Contacts.ContactPlanning.CommandWindow.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "command_window_report.v2",
    revision: 2,
    family: "command_window_report",
    version: 2,
    nested_contracts: ["operational_timeline_report.v2"]

  alias Orbital.Contacts.ContactPlanning.CommandWindow

  import Orbital.Artifact.PrimitiveValidation,
    only: [expect_field_equals: 5, expect_field_equals: 6]

  alias Orbital.Artifact.CollectionAggregation

  @model_limits {CommandWindow, :capabilities, [], :known_limits}

  schema_contract_field()
  field(:model, :string, required: true, const: "artifact_only_command_window_report")
  field(:source, :string, required: true)
  field(:window_count, :integer, required: true, min: 0)
  field(:command_count, :integer, required: true, min: 0)
  field(:tracking_count, :integer, required: true, min: 0)
  field(:uplink_count, :integer, required: true, min: 0)
  field(:health_check_count, :integer, required: true, min: 0)
  field(:review_required_count, :integer, required: true, min: 0)
  field(:source_window_lineage_count, :integer, required: true, min: 0)

  field(:rows, list_of(nested(Orbital.Contacts.ContactPlanning.CommandWindow.ReportSpec.Rows)),
    required: true
  )

  field(:assumptions, :map, required: true)

  field(:model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match command window report model limits"
  )

  field(:activity_ids_by_window_type, map_of(list_of(:string)))
  field(:review_activity_ids_by_required_operator_action, map_of(list_of(:string)))

  # Counts and row-derived indexes must agree with the rows.
  def semantic_checks(report, path) do
    rows = report |> Map.get("rows", []) |> Enum.filter(&is_map/1)
    no_review = CommandWindow.no_review_actions()
    review_rows = Enum.filter(rows, &(&1["required_operator_action"] not in no_review))

    []
    |> expect_field_equals(path, report, "window_count", length(rows))
    |> type_count(path, report, rows, "command_count", "command_window")
    |> type_count(path, report, rows, "tracking_count", "tracking_window")
    |> type_count(path, report, rows, "uplink_count", "uplink_window")
    |> type_count(path, report, rows, "health_check_count", "health_check_window")
    |> expect_field_equals(path, report, "review_required_count", length(review_rows))
    |> expect_field_equals(
      path,
      report,
      "activity_ids_by_window_type",
      CollectionAggregation.row_ids_by_field(rows, "window_type", "activity_id"),
      "must equal row-derived activity_ids_by_window_type"
    )
    |> expect_field_equals(
      path,
      report,
      "review_activity_ids_by_required_operator_action",
      CollectionAggregation.row_ids_by_field(
        review_rows,
        "required_operator_action",
        "activity_id"
      ),
      "must equal row-derived review_activity_ids_by_required_operator_action"
    )
    |> expect_field_equals(
      path,
      report,
      "source_window_lineage_count",
      Enum.count(rows, &(&1["has_source_window"] == true))
    )
    |> Enum.reverse()
  end

  defp type_count(issues, path, report, rows, field, window_type),
    do:
      expect_field_equals(
        issues,
        path,
        report,
        field,
        Enum.count(rows, &(&1["window_type"] == window_type))
      )
end
