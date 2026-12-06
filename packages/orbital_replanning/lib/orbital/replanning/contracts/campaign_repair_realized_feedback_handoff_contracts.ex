defmodule Orbital.Replanning.Contracts.CampaignRepairRealizedFeedbackHandoffContracts do
  @moduledoc false

  import Orbital.Replanning.Contracts.CampaignRepairHandoffValidation,
    only: [
      indexed_rows: 2,
      row_source: 1,
      validate_equal: 5,
      validate_source_copies: 6,
      validate_source_identities: 6
    ]

  @repair_feedback_source "campaign_repair.source_timeline_feedback_report.rows"

  def validate(
        issues,
        %{"source_timeline_feedback_report" => %{"rows" => feedback_rows}} = artifact
      )
      when is_list(feedback_rows) do
    realized_feedback_rows = Enum.filter(feedback_rows, &realized_feedback_row?/1)

    issues
    |> validate_operator_review_handoff(artifact, realized_feedback_rows)
    |> validate_scheduler_handoff_fields(artifact, realized_feedback_rows)
  end

  def validate(issues, _artifact), do: issues

  defp validate_operator_review_handoff(
         issues,
         %{"operator_review_package" => %{} = package},
         feedback_rows
       ) do
    review_rows = indexed_rows(Map.get(package, "rows"), &operator_feedback_row?/1)

    issues
    |> validate_equal(
      "$.operator_review_package.rows",
      length(review_rows),
      length(feedback_rows),
      "must contain one Repair realized-feedback review row per enclosing report row"
    )
    |> validate_source_copies(
      "$.operator_review_package.rows",
      review_rows,
      feedback_rows,
      [["source_feedback"]],
      "must match the corresponding enclosing Repair timeline-feedback report row"
    )
  end

  defp validate_operator_review_handoff(issues, _artifact, _feedback_rows), do: issues

  defp validate_scheduler_handoff_fields(
         issues,
         %{"scheduler_handoff_manifest" => %{} = manifest},
         feedback_rows
       ) do
    import_rows = indexed_rows(Map.get(manifest, "rows"), &scheduler_handoff_feedback_row?/1)

    issues
    |> validate_equal(
      "$.scheduler_handoff_manifest.rows",
      length(import_rows),
      length(feedback_rows),
      "must contain one Repair realized-feedback import row per enclosing report row"
    )
    |> validate_source_identities(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      List.duplicate(@repair_feedback_source, length(feedback_rows)),
      [["source"], ["source_review_row", "source"]],
      "must match the enclosing Repair timeline-feedback family"
    )
    |> validate_source_copies(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      feedback_rows,
      [
        ["source_feedback"],
        ["source_review_row", "source_feedback"]
      ],
      "must match the corresponding enclosing Repair timeline-feedback report row"
    )
  end

  defp validate_scheduler_handoff_fields(issues, _artifact, _feedback_rows), do: issues

  defp realized_feedback_row?(%{} = row), do: Map.get(row, "status") != "planned_only"
  defp realized_feedback_row?(_row), do: false

  defp operator_feedback_row?(row) do
    Map.get(row, "review_type") == "realized_feedback" and
      row_source(row) == @repair_feedback_source
  end

  defp scheduler_handoff_feedback_row?(row) do
    (Map.get(row, "source_review_type") == "realized_feedback" or
       Map.get(row, "import_action") in ["record_realized_feedback", "review_realized_feedback"]) and
      row_source(row) == @repair_feedback_source
  end
end
