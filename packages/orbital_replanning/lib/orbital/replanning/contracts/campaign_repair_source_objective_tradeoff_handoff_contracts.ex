defmodule Orbital.Replanning.Contracts.CampaignRepairSourceObjectiveTradeoffHandoffContracts do
  @moduledoc false

  import Orbital.Replanning.Contracts.CampaignRepairHandoffValidation,
    only: [
      indexed_rows: 2,
      row_source: 1,
      validate_equal: 5,
      validate_source_copies: 6,
      validate_source_identities: 6
    ]

  @repair_source_tradeoff "campaign_repair.source_objective_tradeoff_report.tradeoffs"

  def validate(issues, artifact) when is_map(artifact) do
    tradeoffs = source_tradeoffs(artifact)

    issues
    |> validate_operator_review_handoff(artifact, tradeoffs)
    |> validate_scheduler_handoff_fields(artifact, tradeoffs)
  end

  def validate(issues, _artifact), do: issues

  defp source_tradeoffs(%{"source_objective_tradeoff_report" => %{"tradeoffs" => tradeoffs}})
       when is_list(tradeoffs),
       do: tradeoffs

  defp source_tradeoffs(_artifact), do: []

  defp validate_operator_review_handoff(
         issues,
         %{"operator_review_package" => %{} = package},
         tradeoffs
       ) do
    review_rows = indexed_rows(Map.get(package, "rows"), &operator_tradeoff_row?/1)

    issues
    |> validate_equal(
      "$.operator_review_package.rows",
      length(review_rows),
      length(tradeoffs),
      "must contain one Repair source objective-tradeoff review row per enclosing report row"
    )
    |> validate_source_copies(
      "$.operator_review_package.rows",
      review_rows,
      tradeoffs,
      [["source_objective_tradeoff"]],
      "must match the corresponding enclosing Repair source objective-tradeoff report row"
    )
  end

  defp validate_operator_review_handoff(issues, _artifact, _tradeoffs), do: issues

  defp validate_scheduler_handoff_fields(
         issues,
         %{"scheduler_handoff_manifest" => %{} = manifest},
         tradeoffs
       ) do
    import_rows = indexed_rows(Map.get(manifest, "rows"), &scheduler_handoff_tradeoff_row?/1)

    issues
    |> validate_equal(
      "$.scheduler_handoff_manifest.rows",
      length(import_rows),
      length(tradeoffs),
      "must contain one Repair source objective-tradeoff import row per enclosing report row"
    )
    |> validate_source_identities(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      List.duplicate(@repair_source_tradeoff, length(tradeoffs)),
      [["source"], ["source_review_row", "source"]],
      "must match the enclosing Repair source objective-tradeoff family"
    )
    |> validate_source_copies(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      tradeoffs,
      [
        ["source_objective_tradeoff"],
        ["source_review_row", "source_objective_tradeoff"]
      ],
      "must match the corresponding enclosing Repair source objective-tradeoff report row"
    )
  end

  defp validate_scheduler_handoff_fields(issues, _artifact, _tradeoffs), do: issues

  defp operator_tradeoff_row?(row) do
    Map.get(row, "review_type") == "objective_tradeoff_review" and
      row_source(row) == @repair_source_tradeoff
  end

  defp scheduler_handoff_tradeoff_row?(row) do
    (Map.get(row, "source_review_type") == "objective_tradeoff_review" or
       Map.get(row, "import_action") == "review_objective_tradeoff") and
      row_source(row) == @repair_source_tradeoff
  end
end
