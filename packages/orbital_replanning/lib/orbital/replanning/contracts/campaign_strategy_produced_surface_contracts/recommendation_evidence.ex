defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.RecommendationEvidence do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for branch metadata, ranked-branch eligibility, recommended-branch evidence, branch comparison identity and assumptions, and the strategy ranking comparison and Pareto frontier evidence.
  """

  alias Orbital.Replanning.BranchComparisonReport

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_equal: 5]

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support

  @recommendation_reasons %{
    "auto_approvable" => "best_expected_score_within_auto_approval_policy",
    "operator_review_required" => "best_expected_score_requiring_operator_review",
    "blocked_by_policy" => "all_branches_blocked_highest_score_reported_for_review"
  }
  @branch_comparison_assumptions %{
    "branch_order" => "score_descending_then_branch_id",
    "score_delta_from_recommended" => "row_score_minus_recommended_branch_score",
    "score" => "probability_weighted_expected_score",
    "raw_score" => "score_before_branch_probability_multiplier",
    "branch_probability" => "independent branch likelihood or confidence multiplier in [0,1]",
    "expected_score" => "raw_score_times_branch_probability_times_probability_weight",
    "blocked_branches_remain_visible" => true
  }
  @strategy_ranking_comparison_fields %{
    "source" => "campaign_strategy.branch_comparison_report",
    "objective" => "strategy_branch_score",
    "objective_direction" => "maximize",
    "left_label" => "normalized_branch_order",
    "right_label" => "score_ranked_branches"
  }
  @strategy_ranking_comparison_assumptions %{
    "comparison_scope" => "ranked_scenario_rows",
    "rank_source" => "input_order",
    "external_solver" => false
  }
  @strategy_pareto_frontier_fields ~w(
    source
    alternative_count
    objective_count
    frontier_count
    dominated_count
    frontier_ids
    dominated_ids
    objective_directions
    assumptions
  )
  @strategy_pareto_frontier_row_fields ~w(
    id
    scenario_id
    objective_values
    objective_keys
    frontier
    dominated_by_ids
    dominates_ids
  )

  def validate(issues, artifact) do
    issues
    |> validate_branch_metadata(artifact)
    |> validate_ranked_branch_eligibility(artifact)
    |> validate_recommended_branch_evidence(artifact)
    |> validate_branch_comparison_identity(artifact)
    |> validate_branch_comparison_assumptions(artifact)
    |> validate_strategy_ranking_comparison_identity(artifact)
    |> validate_strategy_ranking_comparison_score_ranked_evidence(artifact)
    |> validate_strategy_pareto_frontier_evidence(artifact)
  end

  defp validate_branch_metadata(
         issues,
         %{"branches" => branches, "strategy_metadata" => %{} = metadata}
       )
       when is_list(branches) do
    issues =
      expect_equal(
        issues,
        "$.strategy_metadata",
        metadata,
        "branch_count",
        length(branches)
      )

    case Enum.filter(branches, &(is_map(&1) and Map.get(&1, "branch_id") == "baseline")) do
      [_baseline] ->
        expect_equal(
          issues,
          "$.strategy_metadata",
          metadata,
          "baseline_branch_id",
          "baseline"
        )

      _missing_or_ambiguous_baseline ->
        issues
    end
  end

  defp validate_branch_metadata(issues, _artifact), do: issues

  defp validate_ranked_branch_eligibility(
         issues,
         %{
           "branches" => branches,
           "recommendation" => %{"ranked_branch_ids" => ranked_branch_ids}
         } = artifact
       )
       when is_list(branches) and is_list(ranked_branch_ids) do
    if Enum.all?(branches, &valid_branch_rank_input?/1) and
         Enum.all?(ranked_branch_ids, &is_binary/1) do
      branch_ids = Enum.map(branches, &Map.fetch!(&1, "branch_id"))

      selectable_branch_ids =
        branches
        |> Enum.reject(&(&1["approval_status"] == "blocked_by_policy"))
        |> Enum.map(&Map.fetch!(&1, "branch_id"))

      expected_branch_ids =
        case Map.get(artifact, "recommendation_eligibility") do
          %{"mode" => "hard", "eligible_ranked_branch_ids" => eligible_ids}
          when is_list(eligible_ids) ->
            eligible_ids

          _eligibility ->
            if selectable_branch_ids == [], do: branch_ids, else: selectable_branch_ids
        end

      if ranked_branch_ids == expected_branch_ids do
        issues
      else
        [
          error(
            "$.recommendation.ranked_branch_ids",
            "must equal the deterministic eligible branch IDs for the active recommendation mode"
          )
          | issues
        ]
      end
    else
      issues
    end
  end

  defp validate_ranked_branch_eligibility(issues, _artifact), do: issues

  defp valid_branch_rank_input?(%{"branch_id" => id, "approval_status" => status}),
    do: is_binary(id) and is_binary(status)

  defp valid_branch_rank_input?(_branch), do: false

  defp validate_recommended_branch_evidence(
         issues,
         %{
           "branches" => branches,
           "recommendation" =>
             %{"recommended_branch_id" => recommended_branch_id} =
               recommendation
         }
       )
       when is_list(branches) and is_binary(recommended_branch_id) do
    case Enum.filter(
           branches,
           &(is_map(&1) and Map.get(&1, "branch_id") == recommended_branch_id)
         ) do
      [recommended_branch] ->
        issues
        |> validate_optional_copy(
          "$.recommendation.approval_status",
          recommendation,
          "approval_status",
          Map.get(recommended_branch, "approval_status"),
          "must match the recommended branch approval_status"
        )
        |> validate_optional_copy(
          "$.recommendation.risks_remaining",
          recommendation,
          "risks_remaining",
          Map.get(recommended_branch, "risk_indicators"),
          "must match the recommended branch risk_indicators"
        )
        |> validate_optional_copy(
          "$.recommendation.requires_approval",
          recommendation,
          "requires_approval",
          Map.get(recommended_branch, "approval_requirements"),
          "must match the recommended branch approval_requirements"
        )
        |> validate_recommendation_reason(recommendation, recommended_branch)

      _missing_or_ambiguous_branch ->
        issues
    end
  end

  defp validate_recommended_branch_evidence(issues, _artifact), do: issues

  defp validate_recommendation_reason(issues, recommendation, recommended_branch) do
    case Map.fetch(@recommendation_reasons, Map.get(recommended_branch, "approval_status")) do
      {:ok, expected_reason} ->
        validate_optional_copy(
          issues,
          "$.recommendation.reason",
          recommendation,
          "reason",
          expected_reason,
          "must match the recommended branch approval_status reason"
        )

      :error ->
        issues
    end
  end

  defp validate_branch_comparison_identity(
         issues,
         %{
           "branches" => branches,
           "recommendation" => %{} = recommendation,
           "branch_comparison_report" => %{"rows" => rows} = report
         }
       )
       when is_list(branches) and is_list(rows) do
    issues =
      validate_optional_copy(
        issues,
        "$.branch_comparison_report.recommended_branch_id",
        report,
        "recommended_branch_id",
        Map.get(recommendation, "recommended_branch_id"),
        "must match the enclosing CampaignStrategy recommendation"
      )

    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) do
      branch_ids = Enum.map(branches, &Map.fetch!(&1, "branch_id"))
      report_branch_ids = Enum.map(rows, &Map.fetch!(&1, "branch_id"))

      if report_branch_ids == branch_ids do
        rows
        |> Enum.with_index(1)
        |> Enum.reduce(issues, fn {row, rank}, acc ->
          branch_id = Map.fetch!(row, "branch_id")
          path = "$.branch_comparison_report.rows[#{rank - 1}]"

          acc
          |> validate_optional_copy(
            path <> ".id",
            row,
            "id",
            "branch_comparison:#{branch_id}",
            "must match the deterministic branch comparison row ID"
          )
          |> validate_optional_copy(
            path <> ".rank",
            row,
            "rank",
            rank,
            "must match the one-based branch comparison row position"
          )
        end)
      else
        [
          error(
            "$.branch_comparison_report.rows",
            "branch_id values must match enclosing CampaignStrategy branches in order"
          )
          | issues
        ]
      end
    else
      issues
    end
  end

  defp validate_branch_comparison_identity(issues, _artifact), do: issues

  defp validate_branch_comparison_assumptions(
         issues,
         %{
           "branch_comparison_report" => %{"assumptions" => assumptions},
           "recommendation_eligibility" => %{"mode" => "hard"}
         }
       )
       when is_map(assumptions) do
    hard_assumptions =
      @branch_comparison_assumptions
      |> Map.put(
        "score_delta_from_recommended",
        "row_score_minus_recommended_branch_score_or_null_without_recommendation"
      )

    Enum.reduce(hard_assumptions, issues, fn {field, expected}, acc ->
      validate_optional_copy(
        acc,
        "$.branch_comparison_report.assumptions.#{field}",
        assumptions,
        field,
        expected,
        "must match the deterministic branch comparison assumption"
      )
    end)
  end

  defp validate_branch_comparison_assumptions(
         issues,
         %{"branch_comparison_report" => %{"assumptions" => assumptions}}
       )
       when is_map(assumptions) do
    Enum.reduce(@branch_comparison_assumptions, issues, fn {field, expected}, acc ->
      validate_optional_copy(
        acc,
        "$.branch_comparison_report.assumptions.#{field}",
        assumptions,
        field,
        expected,
        "must match the deterministic branch comparison assumption"
      )
    end)
  end

  defp validate_branch_comparison_assumptions(issues, _artifact), do: issues

  defp validate_strategy_ranking_comparison_identity(
         issues,
         %{"ranking_comparison_report" => %{} = report}
       ) do
    issues =
      Enum.reduce(@strategy_ranking_comparison_fields, issues, fn {field, expected}, acc ->
        validate_optional_copy(
          acc,
          "$.ranking_comparison_report.#{field}",
          report,
          field,
          expected,
          "must match the CampaignStrategy ranking-report producer identity"
        )
      end)

    case Map.get(report, "assumptions") do
      %{} = assumptions ->
        Enum.reduce(
          @strategy_ranking_comparison_assumptions,
          issues,
          fn {field, expected}, acc ->
            validate_optional_copy(
              acc,
              "$.ranking_comparison_report.assumptions.#{field}",
              assumptions,
              field,
              expected,
              "must match the deterministic ranking-comparison assumption"
            )
          end
        )

      _assumptions ->
        issues
    end
  end

  defp validate_strategy_ranking_comparison_identity(issues, _artifact), do: issues

  defp validate_strategy_ranking_comparison_score_ranked_evidence(
         issues,
         %{
           "branches" => branches,
           "ranking_comparison_report" => %{"rows" => rows} = report
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_score_input?/1) and Enum.all?(rows, &is_map/1) do
      branch_count = length(branches)

      issues =
        Enum.reduce(
          [
            {"left_count", branch_count},
            {"right_count", branch_count},
            {"matched_count", branch_count},
            {"left_only_count", 0},
            {"right_only_count", 0},
            {"row_count", branch_count}
          ],
          issues,
          fn {field, expected}, acc ->
            validate_optional_copy(
              acc,
              "$.ranking_comparison_report.#{field}",
              report,
              field,
              expected,
              "must match the deterministic all-branch ranking comparison count"
            )
          end
        )

      issues =
        case {Map.get(report, "winner"), List.first(branches)} do
          {%{} = winner, %{"branch_id" => branch_id}} ->
            validate_optional_copy(
              issues,
              "$.ranking_comparison_report.winner.right_scenario_id",
              winner,
              "right_scenario_id",
              branch_id,
              "must match the first score-ranked CampaignStrategy branch"
            )

          _winner ->
            issues
        end

      if length(rows) == branch_count do
        branches
        |> Enum.zip(rows)
        |> Enum.with_index(1)
        |> Enum.reduce(issues, fn {{branch, row}, rank}, acc ->
          validate_strategy_ranking_comparison_score_ranked_row(acc, branch, row, rank)
        end)
      else
        [
          error(
            "$.ranking_comparison_report.rows",
            "row count must match enclosing CampaignStrategy branches"
          )
          | issues
        ]
      end
    else
      issues
    end
  end

  defp validate_strategy_ranking_comparison_score_ranked_evidence(issues, _artifact),
    do: issues

  defp validate_strategy_ranking_comparison_score_ranked_row(issues, branch, row, rank) do
    path = "$.ranking_comparison_report.rows[#{rank - 1}]"
    branch_id = Map.fetch!(branch, "branch_id")
    branch_score = Map.fetch!(branch, "score")

    issues
    |> validate_optional_copy(
      path <> ".scenario_id",
      row,
      "scenario_id",
      branch_id,
      "must match the score-ranked CampaignStrategy branch"
    )
    |> validate_optional_copy(
      path <> ".status",
      row,
      "status",
      "matched",
      "must remain matched across input-order and score-ranked branches"
    )
    |> validate_optional_copy(
      path <> ".right_rank",
      row,
      "right_rank",
      rank,
      "must match the one-based score-ranked CampaignStrategy branch position"
    )
    |> validate_optional_copy(
      path <> ".left_value",
      row,
      "left_value",
      branch_score,
      "must match the CampaignStrategy branch score"
    )
    |> validate_optional_copy(
      path <> ".right_value",
      row,
      "right_value",
      branch_score,
      "must match the CampaignStrategy branch score"
    )
  end

  defp branch_score_input?(%{"branch_id" => branch_id, "score" => score}),
    do: is_binary(branch_id) and is_number(score)

  defp branch_score_input?(_branch), do: false

  defp validate_strategy_pareto_frontier_evidence(
         issues,
         %{
           "branch_comparison_report" => %{"rows" => branch_rows} = branch_report,
           "pareto_frontier_report" => %{"rows" => rows} = report
         }
       )
       when is_list(branch_rows) and is_list(rows) do
    if Enum.all?(branch_rows, &is_map/1) and Enum.all?(rows, &is_map/1) do
      expected = BranchComparisonReport.pareto_frontier_report(branch_report)

      issues =
        Enum.reduce(@strategy_pareto_frontier_fields, issues, fn field, acc ->
          validate_optional_copy(
            acc,
            "$.pareto_frontier_report.#{field}",
            report,
            field,
            Map.get(expected, field),
            "must match the Pareto report replayed from branch_comparison_report"
          )
        end)

      expected_rows = Map.fetch!(expected, "rows")

      if length(rows) == length(expected_rows) do
        expected_rows
        |> Enum.zip(rows)
        |> Enum.with_index()
        |> Enum.reduce(issues, fn {{expected_row, row}, index}, acc ->
          validate_strategy_pareto_frontier_row(acc, expected_row, row, index)
        end)
      else
        [
          error(
            "$.pareto_frontier_report.rows",
            "rows must match the Pareto report replayed from branch_comparison_report"
          )
          | issues
        ]
      end
    else
      issues
    end
  end

  defp validate_strategy_pareto_frontier_evidence(issues, _artifact), do: issues

  defp validate_strategy_pareto_frontier_row(issues, expected_row, row, index) do
    path = "$.pareto_frontier_report.rows[#{index}]"

    Enum.reduce(@strategy_pareto_frontier_row_fields, issues, fn field, acc ->
      validate_optional_copy(
        acc,
        path <> ".#{field}",
        row,
        field,
        Map.get(expected_row, field),
        "must match the Pareto row replayed from branch_comparison_report"
      )
    end)
  end
end
