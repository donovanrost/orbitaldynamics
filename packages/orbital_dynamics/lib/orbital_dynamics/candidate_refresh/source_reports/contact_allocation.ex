defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactAllocation do
  @moduledoc false

  # contact_allocation_report.v1 reports: direct and result artifact reports or
  # contact allocation summaries, and the contact allocation review rows of
  # review packages and import manifests.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  @fields [
    "source_contact_allocation_report",
    "contact_allocation_report",
    "source_contact_allocation_summary",
    "contact_allocation_summary",
    "source_contact_allocation_station_pressure_summary",
    "contact_allocation_station_pressure_summary",
    "source_contact_allocation_reservation_conflict_summary",
    "contact_allocation_reservation_conflict_summary",
    "source_contact_allocation_capacity_pack_summary",
    "contact_allocation_capacity_pack_summary",
    "source_contact_allocation_provider_reservation_request_summary",
    "contact_allocation_provider_reservation_request_summary"
  ]
  @review {"contact_allocation_review", "review_contact_allocation", "source_contact_allocation"}

  @summary_models [
    "artifact_only_contact_allocation_summary",
    "artifact_only_contact_allocation_station_pressure_summary",
    "artifact_only_contact_allocation_reservation_conflict_summary",
    "artifact_only_contact_allocation_capacity_pack_summary"
  ]
  @provider_reservation_request_summary_model "artifact_only_contact_allocation_provider_reservation_request_summary"
  @provider_reservation_request_row_keys [
    {"rows", :rows},
    {"provider_reservation_request_rows", :provider_reservation_request_rows},
    {"provider_reservation_review_rows", :provider_reservation_review_rows}
  ]
  @provider_reservation_request_row_fields [
    "provider_reservation_request_rows",
    "provider_reservation_review_rows"
  ]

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
        report?(report) -> {entry_path, report}
        summary_report = report_from_summary(report) -> {entry_path, summary_report}
        true -> nil
      end
    end)
  end

  def report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "contact_allocation_report.v1"]
  end

  def report?(_report), do: false

  defp report_from_summary(summary) do
    cond do
      value(summary, "model", :model) in @summary_models and
          is_list(value(summary, "rows", :rows)) ->
        SourceReportSummary.ContactAllocation.report_from_summary(summary)

      provider_reservation_request_summary?(summary) ->
        SourceReportSummary.ContactAllocation.report_from_provider_reservation_request_summary(
          summary
        )

      true ->
        nil
    end
  end

  defp provider_reservation_request_summary?(summary) do
    value(summary, "model", :model) == @provider_reservation_request_summary_model and
      (Enum.any?(@provider_reservation_request_row_keys, fn {string_key, atom_key} ->
         is_list(value(summary, string_key, atom_key))
       end) or
         summary
         |> Map.keys()
         |> Enum.any?(fn key ->
           key = to_string(key)

           String.starts_with?(key, "provider_reservation_") and
             key not in @provider_reservation_request_row_fields
         end))
  end

  defp value(map, string_key, atom_key), do: Map.get(map, string_key) || Map.get(map, atom_key)

  defp review_report(artifact_key, path, container),
    do: Collection.review_report(artifact_key, path, container, @review, &row/1, &report/4)

  defp row(row) do
    Collection.review_row(row, ["source_contact_allocation"], [
      {"contact_id", row["contact_id"] || row["activity_id"] || row["subject_id"]},
      {"type", row["activity_type"]},
      {"allocation_status", row["allocation_status"]},
      {"effective_allocation_status", row["effective_allocation_status"]},
      {"review_status", row["review_status"]},
      {"approval_status", row["approval_status"]}
    ])
  end

  defp report(path, source, rows, artifact) do
    report =
      Collection.report(
        %{
          "schema_contract" => "contact_allocation_report.v1",
          "model" => "preserved_contact_allocation_rows",
          "source" => source,
          "rows" => rows,
          "row_count" => length(rows),
          "allocation_status_counts" => Collection.count_rows(rows, "allocation_status"),
          "effective_allocation_status_counts" =>
            Collection.count_rows(rows, "effective_allocation_status")
        },
        artifact
      )

    {path, report}
  end
end
