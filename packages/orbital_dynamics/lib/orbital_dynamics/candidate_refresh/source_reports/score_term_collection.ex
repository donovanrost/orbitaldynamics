defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ScoreTermCollection do
  @moduledoc false

  # score_term_report.v1 reports: direct and result artifact reports, then
  # reports rebuilt from score term review rows of operator review packages
  # and cadence import manifests.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection,
    only: [field: 2, maybe_put: 3, stringify_keys: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection

  @source_keys {"source_score_term_report", "score_term_report"}

  def score_term_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    ReportCollection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      @source_keys,
      &report?/1,
      operator_review: &operator_review_package_report/2,
      cadence_import: &cadence_import_manifest_report/2
    )
  end

  defp report?(%{} = report) do
    rows = field(report, :rows)
    schema_contract = field(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "score_term_report.v1"]
  end

  defp report?(_report), do: false

  defp operator_review_package_report(path, package) do
    package = stringify_keys(package)

    report_from_embedded_rows(
      "#{path}.rows.source_score_term",
      "operator_review_package.rows.source_score_term",
      package
      |> Map.get("rows", [])
      |> rows_matching(&(&1["review_type"] == "score_term_review")),
      package
    )
  end

  defp cadence_import_manifest_report(path, manifest) do
    manifest = stringify_keys(manifest)

    report_from_embedded_rows(
      "#{path}.rows.source_score_term",
      "cadence_import_manifest.rows.source_score_term",
      manifest
      |> Map.get("rows", [])
      |> rows_matching(fn row ->
        row["source_review_type"] == "score_term_review" or
          row["import_action"] == "review_score_term"
      end),
      manifest
    )
  end

  defp rows_matching(rows, predicate) do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.filter(predicate)
    |> Enum.map(&row_from_review_or_import_row/1)
    |> Enum.reject(&is_nil/1)
  end

  defp row_from_review_or_import_row(%{} = row) do
    embedded =
      cond do
        is_map(row["source_score_term"]) ->
          row["source_score_term"]

        is_map(get_in(row, ["source_review_row", "source_score_term"])) ->
          get_in(row, ["source_review_row", "source_score_term"])

        true ->
          %{}
      end

    embedded =
      case embedded do
        %{} = score_term -> stringify_keys(score_term)
        _score_term -> %{}
      end

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> Map.put_new("id", row["term_id"] || row["subject_id"] || row["id"])
    |> Map.put_new("term_key", row["term_key"] || row["score_term_key"])
    |> Map.put_new("value", row["value"] || row["score_term_value"])
    |> compact_map()
    |> case do
      score_term_row when is_map(score_term_row) ->
        if score_term_key(score_term_row) not in [nil, ""], do: score_term_row

      _score_term_row ->
        nil
    end
  end

  defp score_term_key(row) do
    row["term_key"] ||
      row["score_term_key"] ||
      row["metric"] ||
      row["name"] ||
      row["key"]
  end

  defp report_from_embedded_rows(_path, _source, [], _artifact), do: nil

  defp report_from_embedded_rows(path, source, rows, artifact) do
    report =
      %{
        "schema_contract" => "score_term_report.v1",
        "model" => "preserved_score_term_rows",
        "source" => %{"artifact_source" => source},
        "rows" => rows,
        "row_count" => length(rows),
        "score_term_keys" => score_term_keys(rows),
        "assumptions" => %{
          "candidate_refresh_replay" =>
            "only explicitly routed gap-like score terms become refresh objectives"
        }
      }
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put(
        "trust_boundary",
        ReportCollection.trust_boundary(stringify_keys(artifact))
      )
      |> compact_map()

    {path, report}
  end

  defp score_term_keys(rows) do
    rows
    |> Enum.map(&score_term_key/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
