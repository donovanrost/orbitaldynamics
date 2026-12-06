defmodule Orbital.Replanning.Contracts.CampaignRepairConstraintHandoffContracts do
  @moduledoc false

  import Orbital.Replanning.Contracts.CampaignRepairHandoffValidation,
    only: [
      indexed_rows: 2,
      row_source: 1,
      validate_equal: 5,
      validate_source_copies: 6,
      validate_source_identities: 6
    ]

  @repair_source_constraint "campaign_repair.source_constraint_report.rows"

  def validate(issues, artifact) when is_map(artifact) do
    constraint_rows = source_rows(artifact)
    source_rows = Enum.filter(constraint_rows, &reviewable_constraint?/1)

    issues
    |> validate_operator_review_handoff(artifact, source_rows)
    |> validate_scheduler_handoff_fields(artifact, source_rows)
  end

  def validate(issues, _artifact), do: issues

  defp source_rows(%{"source_constraint_report" => %{"rows" => rows}}) when is_list(rows),
    do: rows

  defp source_rows(_artifact), do: []

  defp validate_operator_review_handoff(
         issues,
         %{"operator_review_package" => %{} = package},
         constraint_rows
       ) do
    review_rows = indexed_rows(Map.get(package, "rows"), &operator_constraint_row?/1)

    issues
    |> validate_equal(
      "$.operator_review_package.rows",
      length(review_rows),
      length(constraint_rows),
      "must contain one Repair source constraint review row per enclosing non-passing report row"
    )
    |> validate_source_copies(
      "$.operator_review_package.rows",
      review_rows,
      constraint_rows,
      [["source_constraint_row"]],
      "must match the corresponding enclosing Repair source constraint report row"
    )
  end

  defp validate_operator_review_handoff(issues, _artifact, _constraint_rows), do: issues

  defp validate_scheduler_handoff_fields(
         issues,
         %{"scheduler_handoff_manifest" => %{} = manifest},
         constraint_rows
       ) do
    import_rows = indexed_rows(Map.get(manifest, "rows"), &scheduler_handoff_constraint_row?/1)

    issues
    |> validate_equal(
      "$.scheduler_handoff_manifest.rows",
      length(import_rows),
      length(constraint_rows),
      "must contain one Repair source constraint import row per enclosing non-passing report row"
    )
    |> validate_source_identities(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      List.duplicate(@repair_source_constraint, length(constraint_rows)),
      [["source"], ["source_review_row", "source"]],
      "must match the enclosing Repair source constraint family"
    )
    |> validate_source_copies(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      constraint_rows,
      [
        ["source_constraint_row"],
        ["source_review_row", "source_constraint_row"]
      ],
      "must match the corresponding enclosing Repair source constraint report row"
    )
  end

  defp validate_scheduler_handoff_fields(issues, _artifact, _constraint_rows), do: issues

  defp reviewable_constraint?(%{} = row), do: Map.get(row, "status") != "pass"
  defp reviewable_constraint?(_row), do: false

  defp operator_constraint_row?(row) do
    Map.get(row, "review_type") == "constraint_review" and
      row_source(row) == @repair_source_constraint
  end

  defp scheduler_handoff_constraint_row?(row) do
    (Map.get(row, "source_review_type") == "constraint_review" or
       Map.get(row, "import_action") == "review_constraint") and
      row_source(row) == @repair_source_constraint
  end
end
