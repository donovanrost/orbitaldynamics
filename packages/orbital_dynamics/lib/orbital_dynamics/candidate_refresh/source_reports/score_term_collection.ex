defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ScoreTermCollection do
  @moduledoc false

  # score_term_report.v1 reports: direct and result artifact reports, then
  # reports rebuilt from score term review rows of operator review packages
  # and cadence import manifests. Unlike the other review-backed families,
  # review packages, manifests and their rows turn keyword lists into maps.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  import Collection, only: [field: 2]

  @keys ["source_score_term_report", "score_term_report"]
  @review {"score_term_review", "review_score_term", "source_score_term"}

  def score_term_reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@keys),
      result_artifact: [:artifact | @keys],
      entries: :lists,
      review: &review_report/3,
      report?: &report?/1
    )
  end

  defp report?(%{} = report) do
    rows = field(report, :rows)
    schema_contract = field(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "score_term_report.v1"]
  end

  defp report?(_report), do: false

  defp review_report(kind, path, container),
    do: Collection.review_report(kind, path, container, @review, &row/1, &report/4, :maps)

  defp row(row) do
    row
    |> Collection.review_row(
      ["source_score_term"],
      [
        {"id", row["term_id"] || row["subject_id"] || row["id"]},
        {"term_key", row["term_key"] || row["score_term_key"]},
        {"value", row["value"] || row["score_term_value"]}
      ],
      :maps
    )
    |> then(&if(score_term_key(&1) not in [nil, ""], do: &1))
  end

  defp score_term_key(row) do
    row["term_key"] ||
      row["score_term_key"] ||
      row["metric"] ||
      row["name"] ||
      row["key"]
  end

  defp report(path, source, rows, container) do
    report =
      Collection.with_review_provenance(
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
        },
        container,
        :maps
      )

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
