defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ObjectiveCollection do
  @moduledoc false

  # objective_satisfaction_report.v1 and objective_tradeoff_report.v1 reports:
  # direct and result artifact reports, then reports rebuilt from the objective
  # review rows of operator review packages and cadence import manifests.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  import Collection, only: [field: 2]

  @satisfaction_keys ["source_objective_satisfaction_report", "objective_satisfaction_report"]
  @satisfaction_review {"objective_satisfaction_review", "review_objective_satisfaction",
                        "source_objective_satisfaction"}

  @tradeoff_keys ["source_objective_tradeoff_report", "objective_tradeoff_report"]
  @tradeoff_review {"objective_tradeoff_review", "review_objective_tradeoff",
                    "source_objective_tradeoff"}

  @met_tokens ["satisfied", "complete", "completed", "selected", "met"]

  @unmet_tokens [
    "unsatisfied",
    "not_satisfied",
    "not_met",
    "missing",
    "missed",
    "failed",
    "late",
    "overdue",
    "violated",
    "breached"
  ]

  @partial_tokens [
    "partial",
    "shortfall",
    "insufficient",
    "below_target",
    "below_threshold",
    "under_target",
    "under_threshold",
    "gap",
    "has_gap",
    "at_risk",
    "needs_replan",
    "needs_refresh",
    "requires_attention",
    "degraded",
    "behind_plan"
  ]

  @candidate_available_tokens [
    "candidate_found",
    "candidate_window_available",
    "viable_candidate"
  ]

  @no_candidate_window_tokens ["no_candidate", "no_window", "no_viable_candidate"]

  def objective_satisfaction_reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@satisfaction_keys),
      result_artifact: [:artifact | @satisfaction_keys],
      entries: :lists,
      review: &satisfaction_review_report/3,
      report?: &satisfaction_report?/1
    )
  end

  def objective_tradeoff_reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@tradeoff_keys),
      result_artifact: [:artifact | @tradeoff_keys],
      entries: :lists,
      review: &tradeoff_review_report/3,
      report?: &tradeoff_report?/1
    )
  end

  defp satisfaction_report?(%{} = report) do
    rows = field(report, :rows)
    schema_contract = field(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "objective_satisfaction_report.v1"]
  end

  defp satisfaction_report?(_report), do: false

  defp tradeoff_report?(%{} = report) do
    rows = Map.get(report, "tradeoffs") || Map.get(report, "rows") || Map.get(report, :tradeoffs)
    schema_contract = field(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "objective_tradeoff_report.v1"]
  end

  defp tradeoff_report?(_report), do: false

  # -- objective satisfaction -------------------------------------------------

  defp satisfaction_review_report(kind, path, container) do
    Collection.review_report(
      kind,
      path,
      container,
      @satisfaction_review,
      &satisfaction_row/1,
      &satisfaction_report/4
    )
  end

  defp satisfaction_row(row) do
    row
    |> Collection.review_row(["source_objective_satisfaction"], [
      {"id", row["objective_id"] || row["subject_id"] || row["id"]},
      {"objective", row["objective"] || row["objective_type"]},
      {"status", row["objective_status"]},
      {"target_id", row["target_id"]},
      {"ground_station_id", row["ground_station_id"]}
    ])
    |> then(&if(Map.get(&1, "objective") not in [nil, ""], do: &1))
  end

  defp satisfaction_report(path, source, rows, package) do
    report =
      Collection.with_review_provenance(
        %{
          "schema_contract" => "objective_satisfaction_report.v1",
          "source" => source,
          "rows" => rows,
          "row_count" => length(rows),
          "status_counts" => Collection.count_tokens(rows, "status", &status_value/1)
        },
        package
      )

    {path, report}
  end

  defp status_value(status) when is_boolean(status), do: if(status, do: "met", else: "unmet")
  defp status_value(status), do: status |> Collection.normalized_token() |> status_token()

  defp status_token(status) when status in @met_tokens, do: "met"
  defp status_token(status) when status in @unmet_tokens, do: "unmet"
  defp status_token(status) when status in @partial_tokens, do: "partial"
  defp status_token(status) when status in @candidate_available_tokens, do: "candidate_available"
  defp status_token(status) when status in @no_candidate_window_tokens, do: "no_candidate_window"
  defp status_token(status), do: status

  # -- objective tradeoff -----------------------------------------------------

  defp tradeoff_review_report(kind, path, container) do
    Collection.review_report(
      kind,
      path,
      container,
      @tradeoff_review,
      &tradeoff_row/1,
      &tradeoff_report/4
    )
  end

  defp tradeoff_row(row) do
    Collection.review_row(row, ["source_objective_tradeoff"], [
      {"id", row["tradeoff_id"] || row["subject_id"] || row["id"]},
      {"scenario_id", row["scenario_id"]},
      {"score", row["score"]},
      {"score_delta_from_selected", row["score_delta_from_selected"]},
      {"score_terms", row["score_terms"]}
    ])
  end

  defp tradeoff_report(path, source, rows, package) do
    report =
      Collection.with_review_provenance(
        %{
          "schema_contract" => "objective_tradeoff_report.v1",
          "model" => "preserved_objective_tradeoff_rows",
          "objective" => "preserved branch objective tradeoff replay",
          "source" => %{"artifact_source" => source},
          "tradeoffs" => rows,
          "ranking_count" => length(rows),
          "score_term_keys" => score_term_keys(rows),
          "assumptions" => %{
            "candidate_refresh_replay" =>
              "only explicitly routed gap-like tradeoff rows become refresh objectives"
          }
        },
        package
      )

    {path, report}
  end

  defp score_term_keys(rows) do
    rows
    |> Enum.flat_map(fn row ->
      row
      |> Map.get("score_terms", %{})
      |> case do
        %{} = score_terms -> Map.keys(score_terms)
        _score_terms -> []
      end
    end)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
