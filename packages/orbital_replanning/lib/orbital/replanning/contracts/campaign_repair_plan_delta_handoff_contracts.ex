defmodule Orbital.Replanning.Contracts.CampaignRepairPlanDeltaHandoffContracts do
  @moduledoc false

  import Orbital.Replanning.Contracts.CampaignRepairHandoffValidation,
    only: [indexed_rows: 2, validate_equal: 5, validate_source_copies: 6]

  @repair_delta_source "campaign_repair.deltas"

  def validate(issues, %{"deltas" => deltas} = artifact) when is_list(deltas) do
    issues
    |> validate_operator_review_handoff(artifact, deltas)
    |> validate_scheduler_handoff_fields(artifact, deltas)
  end

  def validate(issues, _artifact), do: issues

  defp validate_operator_review_handoff(
         issues,
         %{"operator_review_package" => %{} = package},
         deltas
       ) do
    plan_delta_rows = indexed_rows(Map.get(package, "rows"), &operator_plan_delta_row?/1)

    issues
    |> validate_equal(
      "$.operator_review_package.plan_delta_count",
      Map.get(package, "plan_delta_count"),
      length(deltas),
      "must match enclosing Repair delta count"
    )
    |> validate_equal(
      "$.operator_review_package.rows",
      length(plan_delta_rows),
      length(deltas),
      "must contain one plan-delta review row per enclosing Repair delta"
    )
    |> validate_source_copies(
      "$.operator_review_package.rows",
      plan_delta_rows,
      deltas,
      [["source_delta"]],
      "must match the corresponding enclosing Repair delta"
    )
  end

  defp validate_operator_review_handoff(issues, _artifact, _deltas), do: issues

  defp validate_scheduler_handoff_fields(
         issues,
         %{"scheduler_handoff_manifest" => %{} = manifest},
         deltas
       ) do
    plan_delta_rows =
      indexed_rows(Map.get(manifest, "rows"), &scheduler_handoff_plan_delta_row?/1)

    issues
    |> validate_equal(
      "$.scheduler_handoff_manifest.rows",
      length(plan_delta_rows),
      length(deltas),
      "must contain one plan-delta import row per enclosing Repair delta"
    )
    |> validate_source_copies(
      "$.scheduler_handoff_manifest.rows",
      plan_delta_rows,
      deltas,
      [["source_delta"]],
      "must match the corresponding enclosing Repair delta"
    )
  end

  defp validate_scheduler_handoff_fields(issues, _artifact, _deltas), do: issues

  defp operator_plan_delta_row?(row) do
    Map.get(row, "review_type") == "plan_delta_review" and
      Map.get(row, "source") == @repair_delta_source
  end

  defp scheduler_handoff_plan_delta_row?(row) do
    Map.get(row, "source_review_type") == "plan_delta_review" or
      Map.get(row, "import_action") == "review_plan_delta"
  end
end
