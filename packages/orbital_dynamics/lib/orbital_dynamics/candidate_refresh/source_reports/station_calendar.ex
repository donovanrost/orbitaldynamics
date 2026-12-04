defmodule OrbitalDynamics.CandidateRefresh.SourceReports.StationCalendar do
  @moduledoc false

  # station_calendar_report.v1 reports: direct and result artifact reports or
  # station calendar precedence summaries, and the station calendar review rows
  # of review packages and import manifests (affected contacts and provider
  # calendar contention groups).

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks

  @fields [
    "source_station_calendar_report",
    "station_calendar_report",
    "source_station_calendar_precedence_summary",
    "station_calendar_precedence_summary"
  ]
  @review {"station_calendar_review", "review_station_calendar", "source_station_calendar_review"}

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

      cond do
        precedence_summary?(report) -> {entry_path, report_from_precedence_summary(report)}
        report?(report) -> {entry_path, report}
        true -> nil
      end
    end)
  end

  def report?(%{} = report) do
    rows = Map.get(report, "affected_contacts") || Map.get(report, :affected_contacts)

    provider_groups =
      Map.get(report, "provider_calendar_contention_groups") ||
        Map.get(report, :provider_calendar_contention_groups)

    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)
    source_summary_schema_contract = Map.get(report, "source_summary_schema_contract")

    ((is_list(rows) or is_list(provider_groups)) and
       schema_contract in [nil, "station_calendar_report.v1"]) or
      source_summary_schema_contract == "station_calendar_precedence_summary.v1"
  end

  def report?(_report), do: false

  # The summary is key-stringified.
  defp precedence_summary?(summary) do
    Map.get(summary, "model") == "artifact_only_station_calendar_precedence_summary" or
      Map.get(summary, "schema_contract") == "station_calendar_precedence_summary.v1"
  end

  defp report_from_precedence_summary(summary) do
    summary
    |> Map.put_new("affected_contacts", [])
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  defp review_report(artifact_key, path, container),
    do: Collection.review_report(artifact_key, path, container, @review, &row/1, &report/4)

  defp row(row) do
    Collection.review_row(row, ["source_station_calendar_review"], [
      {"contact_id", row["contact_id"] || row["subject_id"]},
      {"contact_type", row["activity_type"]}
    ])
  end

  # The package is key-stringified.
  defp report(path, source, rows, package) do
    {provider_contention_rows, affected_contact_rows} =
      Enum.split_with(rows, &provider_contention_row?/1)

    provider_contention_groups = Enum.map(provider_contention_rows, &provider_contention_group/1)

    report =
      Collection.report(
        %{
          "schema_contract" => "station_calendar_report.v1",
          "model" => "preserved_station_calendar_review_rows",
          "source" => source,
          "affected_contacts" => affected_contact_rows,
          "affected_contact_count" => length(affected_contact_rows),
          "provider_calendar_contention_groups" => provider_contention_groups,
          "provider_calendar_contention_group_count" => length(provider_contention_groups)
        },
        package
      )

    {path, report}
  end

  defp provider_contention_row?(row) do
    is_map(row["source_station_calendar_provider_contention"]) or
      row["provider_calendar_contention_status"] not in [nil, ""]
  end

  # The row is a review row rebuilt from a key-stringified row, so the group it
  # embeds is key-stringified.
  defp provider_contention_group(row) do
    embedded =
      case row["source_station_calendar_provider_contention"] do
        %{} = group -> group
        _group -> %{}
      end

    %{
      "id" => row["subject_id"] || row["id"],
      "provider_calendar_contention_status" => row["provider_calendar_contention_status"],
      "ground_station_id" => row["ground_station_id"],
      "starts_at_s" => row["starts_at_s"],
      "ends_at_s" => row["ends_at_s"],
      "entry_count" => row["provider_calendar_contention_entry_count"] || row["entry_count"],
      "entry_ids" => row["provider_calendar_contention_entry_ids"] || row["entry_ids"],
      "provider_ids" => row["provider_calendar_contention_provider_ids"] || row["provider_ids"],
      "provider_entry_ids" =>
        row["provider_calendar_contention_provider_entry_ids"] || row["provider_entry_ids"],
      "availabilities" =>
        row["provider_calendar_contention_availabilities"] || row["availabilities"],
      "directions" => row["provider_calendar_contention_directions"] || row["directions"],
      "reservation_ids" =>
        row["provider_calendar_contention_reservation_ids"] || row["reservation_ids"],
      "reserved_by" => row["provider_calendar_contention_reserved_by"] || row["reserved_by"],
      "reservation_statuses" =>
        row["provider_calendar_contention_reservation_statuses"] || row["reservation_statuses"],
      "trust_boundary_statuses" =>
        row["provider_calendar_contention_trust_boundary_statuses"] ||
          row["trust_boundary_statuses"],
      "source_station_calendar_entries" => row["source_station_calendar_entries"]
    }
    |> Enum.reduce(embedded, fn {key, value}, group -> Map.put_new(group, key, value) end)
    |> Map.put_new("source_station_calendar_provider_contention", embedded)
    |> compact_map()
  end
end
