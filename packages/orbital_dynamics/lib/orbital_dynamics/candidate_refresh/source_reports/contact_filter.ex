defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactFilter do
  @moduledoc false

  # contact_filter_report.v1 reports: direct and result artifact reports, and
  # the contact suppression rows of review packages and import manifests.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks

  @fields ["source_contact_filter_report", "contact_filter_report"]
  @review {"contact_suppression", "review_contact_suppression", "source_contact_suppression"}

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
    rows = Map.get(report, "suppressed_candidates") || Map.get(report, :suppressed_candidates)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "contact_filter_report.v1"]
  end

  def report?(_report), do: false

  defp review_report(artifact_key, path, container),
    do: Collection.review_report(artifact_key, path, container, @review, &row/1, &report/4)

  defp row(row) do
    Collection.review_row(row, ["source_contact_suppression"], [
      {"id", row["activity_id"] || row["subject_id"] || row["id"]},
      {"ground_station_id", row["ground_station_id"]},
      {"suppressed_reason", row["suppressed_reason"] || row["reason"]}
    ])
  end

  # Rows are review rows rebuilt from key-stringified rows.
  defp report(path, source, rows, artifact) do
    report =
      Collection.report(
        %{
          "schema_contract" => "contact_filter_report.v1",
          "model" => "preserved_contact_suppression_rows",
          "source" => source,
          "suppressed_candidates" => rows,
          "suppressed_candidate_count" => length(rows),
          "invalid_contact_input_count" => Enum.count(rows, &invalid_input_row?/1),
          "invalid_contact_input_ids" =>
            rows |> Enum.filter(&invalid_input_row?/1) |> Enum.map(& &1["id"]),
          "suppressed_reason_counts" => Collection.count_rows(rows, "suppressed_reason")
        },
        artifact
      )

    {path, report}
  end

  defp invalid_input_row?(row) do
    row["invalid_contact_input"] == true or
      row["suppressed_reason"] == "invalid_contact_input" or
      row["required_operator_action"] == "review_invalid_contact_filter_input" or
      row["action"] == "review_invalid_contact_filter_input"
  end
end
