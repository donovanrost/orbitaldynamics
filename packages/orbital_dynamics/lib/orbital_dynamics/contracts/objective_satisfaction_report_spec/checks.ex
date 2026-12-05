defmodule OrbitalDynamics.CampaignPlanner.ObjectiveSatisfactionReportSpec.Checks do
  @moduledoc """
  Cross-field checks of `objective_satisfaction_report.v1`: counts and keys derived from the rows. Types, required fields,
  enums and model limits are derived by the spec.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]
  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")

  def validate(issues, path, report) do
    rows = report |> Map.get("rows", []) |> Enum.filter(&is_map/1)

    issues
    |> validate_rows("#{path}.rows", report["rows"], &validate_row/3)
    |> expect_field_equals(path, report, "objective_count", length(rows))
  end

  defp validate_row(issues, path, row) do
    selected_count =
      Enum.find_value(
        ["selected_target_ids", "selected_contact_ids", "selected_activity_ids"],
        fn key ->
          if is_list(row[key]), do: length(row[key])
        end
      )

    candidate_count =
      if is_list(row["candidate_target_ids"]), do: length(row["candidate_target_ids"])

    issues
    |> expect_field_equals(
      path,
      row,
      "candidate_count",
      candidate_count,
      "must equal candidate target ID count"
    )
    |> expect_field_equals(
      path,
      row,
      "selected_count",
      selected_count,
      "must equal selected ID count"
    )
  end
end
