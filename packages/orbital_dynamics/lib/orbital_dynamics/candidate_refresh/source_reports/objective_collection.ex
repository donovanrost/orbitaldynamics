defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ObjectiveCollection do
  @moduledoc false

  # objective_satisfaction_report.v1 and objective_tradeoff_report.v1 reports:
  # direct and result artifact reports, then reports rebuilt from the objective
  # review rows of operator review packages and cadence import manifests.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection,
    only: [field: 2, maybe_put: 3, stringify_keys_preserving_lists: 1, trust_boundary: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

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

  def objective_satisfaction_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    ReportCollection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      {"source_objective_satisfaction_report", "objective_satisfaction_report"},
      &satisfaction_report?/1,
      operator_review: &satisfaction_review_report(&1, &2, :operator_review),
      cadence_import: &satisfaction_review_report(&1, &2, :cadence_import)
    )
  end

  def objective_tradeoff_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    ReportCollection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      {"source_objective_tradeoff_report", "objective_tradeoff_report"},
      &tradeoff_report?/1,
      operator_review: &tradeoff_review_report(&1, &2, :operator_review),
      cadence_import: &tradeoff_review_report(&1, &2, :cadence_import)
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

  # Review rows of `review_type` (operator review packages) or
  # `source_review_type` / `import_action` (cadence import manifests).
  defp review_rows(package, :operator_review, review_type, _import_action, row_fun) do
    package
    |> Map.get("rows", [])
    |> rows_matching(&(&1["review_type"] == review_type), row_fun)
  end

  defp review_rows(manifest, :cadence_import, review_type, import_action, row_fun) do
    manifest
    |> Map.get("rows", [])
    |> rows_matching(
      fn row ->
        row["source_review_type"] == review_type or row["import_action"] == import_action
      end,
      row_fun
    )
  end

  defp rows_matching(rows, predicate, row_fun) do
    rows
    |> Enum.map(&stringify_keys_preserving_lists/1)
    |> Enum.filter(predicate)
    |> Enum.map(row_fun)
    |> Enum.reject(&is_nil/1)
  end

  defp embedded_row(row, key) do
    embedded =
      cond do
        is_map(row[key]) -> row[key]
        is_map(get_in(row, ["source_review_row", key])) -> get_in(row, ["source_review_row", key])
        true -> %{}
      end

    case embedded do
      %{} = embedded -> stringify_keys_preserving_lists(embedded)
      _embedded -> %{}
    end
  end

  defp review_source(:operator_review, rows_key), do: "operator_review_package.rows.#{rows_key}"
  defp review_source(:cadence_import, rows_key), do: "cadence_import_manifest.rows.#{rows_key}"

  # -- objective satisfaction -------------------------------------------------

  defp satisfaction_review_report(path, package, review) do
    package = stringify_keys_preserving_lists(package)
    rows_key = "source_objective_satisfaction"

    satisfaction_report_from_rows(
      "#{path}.rows.#{rows_key}",
      review_source(review, rows_key),
      review_rows(
        package,
        review,
        "objective_satisfaction_review",
        "review_objective_satisfaction",
        &satisfaction_row/1
      ),
      package
    )
  end

  defp satisfaction_row(%{} = row) do
    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded_row(row, "source_objective_satisfaction"))
    |> Map.put_new("id", row["objective_id"] || row["subject_id"] || row["id"])
    |> Map.put_new("objective", row["objective"] || row["objective_type"])
    |> Map.put_new("status", row["objective_status"])
    |> Map.put_new("target_id", row["target_id"])
    |> Map.put_new("ground_station_id", row["ground_station_id"])
    |> compact_map()
    |> case do
      objective_row when is_map(objective_row) ->
        if Map.get(objective_row, "objective") not in [nil, ""], do: objective_row

      _objective_row ->
        nil
    end
  end

  defp satisfaction_row(_row), do: nil

  defp satisfaction_report_from_rows(_path, _source, [], _artifact), do: nil

  defp satisfaction_report_from_rows(path, source, rows, artifact) do
    report =
      %{
        "schema_contract" => "objective_satisfaction_report.v1",
        "source" => source,
        "rows" => rows,
        "row_count" => length(rows),
        "status_counts" => status_counts(rows)
      }
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put("trust_boundary", trust_boundary(stringify_keys_preserving_lists(artifact)))
      |> compact_map()

    {path, report}
  end

  defp status_counts(rows) do
    rows
    |> Enum.map(&(Map.get(&1, "status") |> status_value()))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  defp status_value(status) when is_boolean(status), do: if(status, do: "met", else: "unmet")
  defp status_value(status), do: status |> normalized_token() |> status_token()

  defp status_token(status) when status in @met_tokens, do: "met"
  defp status_token(status) when status in @unmet_tokens, do: "unmet"
  defp status_token(status) when status in @partial_tokens, do: "partial"
  defp status_token(status) when status in @candidate_available_tokens, do: "candidate_available"
  defp status_token(status) when status in @no_candidate_window_tokens, do: "no_candidate_window"
  defp status_token(status), do: status

  defp normalized_token(value) do
    case ValueEncoding.encode_value_preserving_lists(value) do
      nil ->
        nil

      value ->
        value
        |> String.trim()
        |> String.downcase()
        |> String.replace(~r/[\s-]+/, "_")
        |> String.trim("_")
    end
  end

  # -- objective tradeoff -----------------------------------------------------

  defp tradeoff_review_report(path, package, review) do
    package = stringify_keys_preserving_lists(package)
    rows_key = "source_objective_tradeoff"

    tradeoff_report_from_rows(
      "#{path}.rows.#{rows_key}",
      review_source(review, rows_key),
      review_rows(
        package,
        review,
        "objective_tradeoff_review",
        "review_objective_tradeoff",
        &tradeoff_row/1
      ),
      package
    )
  end

  defp tradeoff_row(%{} = row) do
    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded_row(row, "source_objective_tradeoff"))
    |> Map.put_new("id", row["tradeoff_id"] || row["subject_id"] || row["id"])
    |> Map.put_new("scenario_id", row["scenario_id"])
    |> Map.put_new("score", row["score"])
    |> Map.put_new("score_delta_from_selected", row["score_delta_from_selected"])
    |> Map.put_new("score_terms", row["score_terms"])
    |> compact_map()
  end

  defp tradeoff_report_from_rows(_path, _source, [], _artifact), do: nil

  defp tradeoff_report_from_rows(path, source, rows, artifact) do
    report =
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
      }
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put("trust_boundary", trust_boundary(stringify_keys_preserving_lists(artifact)))
      |> compact_map()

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
