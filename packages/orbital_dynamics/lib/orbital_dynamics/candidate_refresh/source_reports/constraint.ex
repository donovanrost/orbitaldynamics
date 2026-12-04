defmodule OrbitalDynamics.CandidateRefresh.SourceReports.Constraint do
  @moduledoc false

  # constraint_report.v1 reports: direct and result artifact reports, and the
  # constraint review rows of review packages and import manifests.

  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.Constraint, as: ConstraintObjectives
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks

  @fields ["source_constraint_report", "constraint_report"]
  @review {"constraint_review", "review_constraint", "source_constraint_row"}

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: @fields,
      result_artifact: [:artifact | @fields],
      review: &review_report/3,
      entries: &entries/2,
      report?: &report?/1
    )
  end

  def entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = Collection.stringify_keys(entry_value)

      if report?(report) do
        {entry_path, report}
      end
    end)
  end

  def report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "constraint_report.v1"]
  end

  def report?(_report), do: false

  defp review_report(artifact_key, path, container),
    do: Collection.review_report(artifact_key, path, container, @review, &row/1, &report/4)

  defp row(row) do
    Collection.review_row(row, ["source_constraint_row"], [
      {"constraint_id", row["constraint_id"] || row["subject_id"] || row["id"]},
      {"status", row["constraint_status"] || row["status"]},
      {"metric", row["metric"]},
      {"value", row["value"]}
    ])
  end

  defp report(path, source, rows, artifact) do
    report =
      Collection.report(
        %{
          "schema_contract" => "constraint_report.v1",
          "model" => "preserved_constraint_rows",
          "source" => source,
          "rows" => rows,
          "row_count" => length(rows),
          "status_counts" =>
            Collection.count_rows(rows, "status", &ConstraintObjectives.status_value/1)
        },
        artifact
      )

    {path, report}
  end
end
