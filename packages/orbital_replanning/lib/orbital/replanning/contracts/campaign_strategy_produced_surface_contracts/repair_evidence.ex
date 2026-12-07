defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.RepairEvidence do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for the branch comparison repair score, repair link selection and repair constraint evidence.
  """

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support

  def validate(issues, artifact) do
    issues
    |> validate_branch_comparison_repair_score_evidence(artifact)
    |> validate_branch_comparison_repair_link_selection_evidence(artifact)
    |> validate_branch_comparison_repair_constraint_evidence(artifact)
  end

  defp validate_branch_comparison_repair_score_evidence(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_repair_score_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_repair_score_evidence(issues, _artifact), do: issues

  defp validate_branch_comparison_repair_score_row(
         issues,
         %{"repair_result" => %{} = repair_result},
         row,
         index
       ) do
    path = "$.branch_comparison_report.rows[#{index}]"
    score_terms = map_value(repair_result, "score_terms")
    score_term_report = map_value(repair_result, "score_term_report")

    issues
    |> validate_optional_copy(
      path <> ".repair_score",
      row,
      "repair_score",
      Map.get(repair_result, "score"),
      "must match the enclosing branch repair score"
    )
    |> validate_optional_copy(
      path <> ".repair_score_term_count",
      row,
      "repair_score_term_count",
      Map.get(score_term_report, "row_count"),
      "must match the enclosing branch repair score_term_report.row_count"
    )
    |> validate_optional_copy(
      path <> ".repair_score_term_keys",
      row,
      "repair_score_term_keys",
      Map.get(score_term_report, "score_term_keys"),
      "must match the enclosing branch repair score_term_report.score_term_keys"
    )
    |> validate_optional_copy(
      path <> ".repair_activity_score",
      row,
      "repair_activity_score",
      Map.get(score_terms, "activity_score"),
      "must match the enclosing branch repair score_terms.activity_score"
    )
    |> validate_optional_copy(
      path <> ".repair_schedule_churn_penalty",
      row,
      "repair_schedule_churn_penalty",
      Map.get(score_terms, "schedule_churn_penalty"),
      "must match the enclosing branch repair score_terms.schedule_churn_penalty"
    )
    |> validate_optional_copy(
      path <> ".repair_schedule_move_penalty",
      row,
      "repair_schedule_move_penalty",
      Map.get(score_terms, "schedule_move_penalty"),
      "must match the enclosing branch repair score_terms.schedule_move_penalty"
    )
  end

  defp validate_branch_comparison_repair_score_row(issues, _branch, _row, _index),
    do: issues

  defp validate_branch_comparison_repair_link_selection_evidence(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_repair_link_selection_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_repair_link_selection_evidence(issues, _artifact),
    do: issues

  defp validate_branch_comparison_repair_link_selection_row(
         issues,
         %{"repair_result" => %{} = repair_result},
         row,
         index
       ) do
    path = "$.branch_comparison_report.rows[#{index}]"
    link_capacity_report = map_value(repair_result, "link_capacity_report")

    issues
    |> validate_optional_copy(
      path <> ".repair_link_contact_count",
      row,
      "repair_link_contact_count",
      Map.get(link_capacity_report, "contact_count"),
      "must match the enclosing branch repair link_capacity_report.contact_count"
    )
    |> validate_optional_copy(
      path <> ".repair_link_selected_contact_count",
      row,
      "repair_link_selected_contact_count",
      Map.get(link_capacity_report, "selected_contact_count"),
      "must match the enclosing branch repair link_capacity_report.selected_contact_count"
    )
    |> validate_optional_copy(
      path <> ".repair_link_selected_estimated_throughput_mb",
      row,
      "repair_link_selected_estimated_throughput_mb",
      Map.get(link_capacity_report, "selected_estimated_throughput_mb"),
      "must match the enclosing branch repair link_capacity_report.selected_estimated_throughput_mb"
    )
    |> validate_optional_copy(
      path <> ".repair_link_selected_capacity_adjusted_throughput_mb",
      row,
      "repair_link_selected_capacity_adjusted_throughput_mb",
      Map.get(link_capacity_report, "selected_capacity_adjusted_throughput_mb"),
      "must match the enclosing branch repair link_capacity_report.selected_capacity_adjusted_throughput_mb"
    )
    |> validate_optional_copy(
      path <> ".repair_link_required_downlink_mb",
      row,
      "repair_link_required_downlink_mb",
      Map.get(link_capacity_report, "required_downlink_mb"),
      "must match the enclosing branch repair link_capacity_report.required_downlink_mb"
    )
    |> validate_optional_copy(
      path <> ".repair_link_selected_downlink_shortfall_mb",
      row,
      "repair_link_selected_downlink_shortfall_mb",
      Map.get(link_capacity_report, "selected_downlink_shortfall_mb"),
      "must match the enclosing branch repair link_capacity_report.selected_downlink_shortfall_mb"
    )
    |> validate_optional_copy(
      path <> ".repair_link_downlink_requirement_status",
      row,
      "repair_link_downlink_requirement_status",
      Map.get(link_capacity_report, "downlink_requirement_status"),
      "must match the enclosing branch repair link_capacity_report.downlink_requirement_status"
    )
    |> validate_optional_copy(
      path <> ".repair_link_actual_throughput_mb",
      row,
      "repair_link_actual_throughput_mb",
      Map.get(link_capacity_report, "actual_throughput_mb"),
      "must match the enclosing branch repair link_capacity_report.actual_throughput_mb"
    )
    |> validate_optional_copy(
      path <> ".repair_link_actual_downlink_completion_ratio",
      row,
      "repair_link_actual_downlink_completion_ratio",
      Map.get(link_capacity_report, "actual_downlink_completion_ratio"),
      "must match the enclosing branch repair link_capacity_report.actual_downlink_completion_ratio"
    )
    |> validate_optional_copy(
      path <> ".repair_link_actual_downlink_shortfall_mb",
      row,
      "repair_link_actual_downlink_shortfall_mb",
      Map.get(link_capacity_report, "actual_downlink_shortfall_mb"),
      "must match the enclosing branch repair link_capacity_report.actual_downlink_shortfall_mb"
    )
    |> validate_optional_copy(
      path <> ".repair_link_actual_downlink_requirement_status",
      row,
      "repair_link_actual_downlink_requirement_status",
      Map.get(link_capacity_report, "actual_downlink_requirement_status"),
      "must match the enclosing branch repair link_capacity_report.actual_downlink_requirement_status"
    )
  end

  defp validate_branch_comparison_repair_link_selection_row(
         issues,
         _branch,
         _row,
         _index
       ),
       do: issues

  defp validate_branch_comparison_repair_constraint_evidence(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_repair_constraint_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_repair_constraint_evidence(issues, _artifact),
    do: issues

  defp validate_branch_comparison_repair_constraint_row(
         issues,
         %{"repair_result" => %{} = repair_result},
         row,
         index
       ) do
    path = "$.branch_comparison_report.rows[#{index}]"
    constraint_report = map_value(repair_result, "constraint_report")

    issues
    |> validate_optional_copy(
      path <> ".repair_constraint_count",
      row,
      "repair_constraint_count",
      Map.get(constraint_report, "constraint_count"),
      "must match the enclosing branch repair constraint_report.constraint_count"
    )
    |> validate_optional_copy(
      path <> ".repair_constraint_row_count",
      row,
      "repair_constraint_row_count",
      Map.get(constraint_report, "row_count"),
      "must match the enclosing branch repair constraint_report.row_count"
    )
    |> validate_optional_copy(
      path <> ".repair_constraint_status",
      row,
      "repair_constraint_status",
      Map.get(constraint_report, "status"),
      "must match the enclosing branch repair constraint_report.status"
    )
    |> validate_optional_copy(
      path <> ".repair_constraint_pass_count",
      row,
      "repair_constraint_pass_count",
      constraint_status_count(constraint_report, "pass"),
      "must match the enclosing branch repair constraint pass count"
    )
    |> validate_optional_copy(
      path <> ".repair_constraint_warning_count",
      row,
      "repair_constraint_warning_count",
      constraint_status_count(constraint_report, "warning"),
      "must match the enclosing branch repair constraint warning count"
    )
    |> validate_optional_copy(
      path <> ".repair_constraint_fail_count",
      row,
      "repair_constraint_fail_count",
      constraint_status_count(constraint_report, "fail"),
      "must match the enclosing branch repair constraint fail count"
    )
    |> validate_optional_copy(
      path <> ".repair_constraint_failed_ids",
      row,
      "repair_constraint_failed_ids",
      constraint_ids_for_status(constraint_report, "fail"),
      "must match the enclosing branch failed repair constraint IDs"
    )
    |> validate_optional_copy(
      path <> ".repair_constraint_warning_ids",
      row,
      "repair_constraint_warning_ids",
      constraint_ids_for_status(constraint_report, "warning"),
      "must match the enclosing branch warning repair constraint IDs"
    )
  end

  defp validate_branch_comparison_repair_constraint_row(issues, _branch, _row, _index),
    do: issues

  defp constraint_status_count(report, status) do
    report
    |> constraint_rows()
    |> Enum.count(&(Map.get(&1, "status") == status))
  end

  defp constraint_ids_for_status(report, status) do
    report
    |> constraint_rows()
    |> Enum.filter(&(Map.get(&1, "status") == status))
    |> Enum.map(&Map.get(&1, "constraint_id"))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp constraint_rows(%{} = report) do
    case Map.get(report, "rows") do
      rows when is_list(rows) -> Enum.filter(rows, &is_map/1)
      _rows -> []
    end
  end
end
