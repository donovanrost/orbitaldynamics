defmodule OrbitalDynamics.Contracts.CampaignObjectiveReportContracts do
  @moduledoc """
  Campaign half of the optimizer/objective contracts: cross-field checks of the objective tradeoff, objective satisfaction and score term reports. Types, required fields, enums and model limits are derived by the specs (`OrbitalDynamics.CampaignPlanner.ObjectiveTradeoffReportSpec`, `ObjectiveSatisfactionReportSpec`, `ScoreTermReportSpec`). `OptimizerObjectiveContracts` keeps the ranking comparison, which the optimization package produces.
  """

  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]
  import Orbital.Artifact.StableIdValidation, only: [validate_stable_id_list: 3]

  @objective_tradeoff_report_models [
    "ranked_timeline_score_term_tradeoffs",
    "repair_score_term_tradeoffs",
    "strategy_branch_score_term_tradeoffs"
  ]

  @score_term_report_models [
    "ranked_timeline_score_terms",
    "repair_score_terms",
    "strategy_branch_score_terms"
  ]

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")

  def objective_tradeoff_report_models, do: @objective_tradeoff_report_models

  def score_term_report_models, do: @score_term_report_models

  def validate_objective_tradeoff_report(issues, path, report) do
    issues
    |> validate_rows("#{path}.tradeoffs", report["tradeoffs"], &validate_objective_tradeoff/3)
    |> validate_objective_tradeoff_report_counts(path, report)
  end

  def validate_objective_satisfaction_report(issues, path, report) do
    issues
    |> validate_rows("#{path}.rows", report["rows"], &validate_objective_satisfaction_row/3)
    |> validate_objective_satisfaction_report_counts(path, report)
  end

  def validate_score_term_report(issues, path, report),
    do: validate_score_term_report_counts(issues, path, report)

  defp validate_objective_tradeoff_report_counts(issues, path, report) do
    tradeoffs =
      report
      |> Map.get("tradeoffs", [])
      |> Enum.filter(&is_map/1)

    score_term_keys =
      tradeoffs
      |> Enum.flat_map(fn row ->
        row
        |> Map.get("score_terms", %{})
        |> case do
          terms when is_map(terms) -> Map.keys(terms)
          _terms -> []
        end
      end)
      |> Enum.uniq()
      |> Enum.sort()

    issues
    |> expect_field_equals(path, report, "ranking_count", length(tradeoffs))
    |> expect_field_equals(
      path,
      report,
      "score_term_keys",
      score_term_keys,
      "must equal row-derived score term keys"
    )
  end

  defp validate_objective_satisfaction_report_counts(issues, path, report) do
    rows =
      report
      |> Map.get("rows", [])
      |> Enum.filter(&is_map/1)

    expect_field_equals(issues, path, report, "objective_count", length(rows))
  end

  defp validate_objective_satisfaction_row(issues, path, row),
    do: validate_objective_satisfaction_row_counts(issues, path, row)

  defp validate_objective_satisfaction_row_counts(issues, path, row) do
    selected_count =
      cond do
        is_list(Map.get(row, "selected_target_ids")) ->
          length(Map.get(row, "selected_target_ids"))

        is_list(Map.get(row, "selected_contact_ids")) ->
          length(Map.get(row, "selected_contact_ids"))

        is_list(Map.get(row, "selected_activity_ids")) ->
          length(Map.get(row, "selected_activity_ids"))

        true ->
          nil
      end

    candidate_count =
      if is_list(Map.get(row, "candidate_target_ids")),
        do: length(Map.get(row, "candidate_target_ids"))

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

  defp validate_objective_tradeoff(issues, path, row) do
    issues
    |> validate_stable_id_list(path <> ".activity_ids", Map.get(row, "activity_ids", []))
    |> expect_field_equals(
      path,
      row,
      "activity_count",
      length(Map.get(row, "activity_ids", [])),
      "must equal activity_ids count"
    )
  end

  defp validate_score_term_report_counts(issues, path, report) do
    rows =
      report
      |> Map.get("rows", [])
      |> Enum.filter(&is_map/1)

    score_term_keys =
      rows
      |> Enum.map(&Map.get(&1, "term_key"))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.sort()

    issues
    |> expect_field_equals(path, report, "row_count", length(rows))
    |> expect_field_equals(
      path,
      report,
      "score_term_keys",
      score_term_keys,
      "must equal row-derived score_term_keys"
    )
  end
end
