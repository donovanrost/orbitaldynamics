defmodule OrbitalDynamics.CandidateRefresh.SourceReports.LinkCapacity do
  @moduledoc false

  # link_capacity_report.v1 reports: direct and result artifact reports or link
  # capacity and relay data path summaries, and the link capacity review rows of
  # review packages and import manifests.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks

  @link_capacity_summary {"artifact_only_link_capacity_summary", "link_capacity_summary.v1"}
  @relay_data_path_summary {"artifact_only_relay_data_path_summary", "relay_data_path_summary.v1"}
  @review {"link_capacity_review", "review_link_capacity", "source_link_capacity"}

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: [
        "source_link_capacity_report",
        "link_capacity_report",
        "source_link_capacity_summary",
        "link_capacity_summary",
        "source_relay_data_path_summary",
        "relay_data_path_summary"
      ],
      result_artifact: [
        :artifact,
        "source_link_capacity_summary",
        "link_capacity_summary",
        "source_relay_data_path_summary",
        "relay_data_path_summary",
        "source_link_capacity_report",
        "link_capacity_report"
      ],
      review: &review_report/3,
      entries: &entries/2,
      report?: &report?/1
    )
  end

  def entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = Collection.stringify_keys(entry_value)

      cond do
        summary?(report, "station_count", @link_capacity_summary) ->
          {entry_path, report_from_summary(report)}

        summary?(report, "route_count", @relay_data_path_summary) ->
          {entry_path, report_from_summary(report)}

        report?(report) ->
          {entry_path, report}

        true ->
          nil
      end
    end)
  end

  def report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    source_summary_schema_contract =
      Map.get(report, "source_summary_schema_contract") ||
        Map.get(report, :source_summary_schema_contract)

    (is_list(rows) and schema_contract in [nil, "link_capacity_report.v1"]) or
      source_summary_schema_contract in ["link_capacity_summary.v1", "relay_data_path_summary.v1"]
  end

  def report?(_report), do: false

  # A link capacity summary counts stations, a relay data path summary routes;
  # the summary is key-stringified.
  defp summary?(summary, count_field, {model, schema_contract}) do
    count = Map.get(summary, count_field)

    (is_integer(count) or is_float(count)) and
      (Map.get(summary, "model") == model or
         Map.get(summary, "schema_contract") == schema_contract)
  end

  defp report_from_summary(summary) do
    summary
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  defp review_report(artifact_key, path, container),
    do: Collection.review_report(artifact_key, path, container, @review, &row/1, &report/4)

  defp row(row) do
    Collection.review_row(row, ["source_link_capacity"], [
      {"ground_station_id", row["ground_station_id"] || row["subject_id"]},
      {"required_downlink_mb", row["required_downlink_mb"]},
      {"selected_downlink_shortfall_mb", row["selected_downlink_shortfall_mb"]},
      {"actual_downlink_shortfall_mb", row["actual_downlink_shortfall_mb"]},
      {"downlink_requirement_status", row["downlink_requirement_status"]},
      {"actual_downlink_requirement_status", row["actual_downlink_requirement_status"]}
    ])
  end

  defp report(path, source, rows, artifact) do
    report =
      Collection.report(
        %{
          "schema_contract" => "link_capacity_report.v1",
          "model" => "preserved_link_capacity_rows",
          "source" => source,
          "rows" => rows,
          "row_count" => length(rows),
          "downlink_requirement_status_counts" =>
            Collection.count_rows(rows, "downlink_requirement_status"),
          "actual_downlink_requirement_status_counts" =>
            Collection.count_rows(rows, "actual_downlink_requirement_status")
        },
        artifact
      )

    {path, report}
  end
end
