defmodule OrbitalDynamics.CandidateRefresh.SourceReports.StationReservation do
  @moduledoc false

  # station_reservation_report.v1 reports: direct and result artifact reports,
  # or station reservation review, hold and hold import readiness summaries
  # preserved as reports.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.StationReservation.HoldSummary

  @fields [
    "source_station_reservation_report",
    "station_reservation_report",
    "source_station_reservation_review_summary",
    "station_reservation_review_summary",
    "source_station_reservation_hold_summary",
    "station_reservation_hold_summary",
    "source_station_reservation_hold_import_readiness_summary",
    "station_reservation_hold_import_readiness_summary"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: @fields,
      result_artifact: [:artifact | @fields],
      entries: &entries/2,
      report?: &report?/1
    )
  end

  def entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = Collection.stringify_keys(entry_value)

      cond do
        report?(report) -> {entry_path, report}
        review_summary?(report) -> {entry_path, report_from_review_summary(report)}
        HoldSummary.summary?(report) -> {entry_path, HoldSummary.report(report)}
        hold_import_readiness_summary?(report) -> {entry_path, report_from_readiness(report)}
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

    (is_list(rows) or is_list(provider_groups)) and
      schema_contract in [nil, "station_reservation_report.v1"]
  end

  def report?(_report), do: false

  # Summaries are key-stringified.

  defp review_summary?(summary) do
    summary["model"] == "artifact_only_station_reservation_review_summary" and
      summary["schema_contract"] in [nil, "station_reservation_review_summary.v1"] and
      is_list(summary["review_rows"])
  end

  defp report_from_review_summary(summary) do
    {affected_rows, provider_rows} = HoldSummary.split_rows(summary, "review_rows")

    %{
      "schema_contract" => "station_reservation_report.v1",
      "model" => "preserved_station_reservation_review_summary",
      "source" => summary["source"],
      "source_summary_model" => summary["model"],
      "source_summary_schema_contract" => summary["schema_contract"],
      "source_artifact_type" => summary["source_artifact_type"],
      "trust_boundary" => Map.get(summary, "trust_boundary"),
      "affected_contacts" => affected_rows,
      "provider_calendar_contention_groups" => provider_rows,
      "reservation_review_status" => summary["reservation_review_status"],
      "reservation_expiration_count" => summary["reservation_expiration_count"],
      "earliest_reservation_expires_at_s" => summary["earliest_reservation_expires_at_s"],
      "reservation_expiration_status_counts" => summary["reservation_expiration_status_counts"],
      "reservation_ids_by_expiration_status" => summary["reservation_ids_by_expiration_status"],
      "review_reservation_ids" => summary["review_reservation_ids"],
      "assumptions" => summary["assumptions"]
    }
    |> put_provenance(summary)
  end

  defp hold_import_readiness_summary?(summary) do
    summary["model"] == "artifact_only_station_reservation_hold_import_readiness_summary" and
      is_list(summary["import_readiness_rows"])
  end

  defp report_from_readiness(summary) do
    {affected_rows, provider_rows} = HoldSummary.split_rows(summary, "import_readiness_rows")

    %{
      "schema_contract" => "station_reservation_report.v1",
      "model" => "preserved_station_reservation_hold_import_readiness_summary",
      "source" => summary["source"],
      "source_summary_model" => summary["model"],
      "source_summary_schema_contract" => summary["schema_contract"],
      "source_artifact_type" => summary["source_artifact_type"],
      "affected_contacts" => affected_rows,
      "provider_calendar_contention_groups" => provider_rows,
      "reservation_hold_count" => summary["reservation_hold_count"],
      "import_readiness_status" => summary["import_readiness_status"],
      "import_classification" => summary["import_classification"],
      "ready_for_import_count" => summary["ready_for_import_count"],
      "review_required_before_import_count" => summary["review_required_before_import_count"],
      "no_import_required_count" => summary["no_import_required_count"],
      "reservation_hold_import_status_counts" => summary["reservation_hold_import_status_counts"],
      "reservation_hold_status_counts" => summary["reservation_hold_status_counts"],
      "reservation_hold_expiration_status_counts" =>
        summary["reservation_hold_expiration_status_counts"],
      "required_import_action_counts" => summary["required_import_action_counts"],
      "reservation_hold_ids" => summary["reservation_hold_ids"],
      "reservation_hold_ids_by_import_status" => summary["reservation_hold_ids_by_import_status"],
      "reservation_hold_ids_by_expiration_status" =>
        summary["reservation_hold_ids_by_expiration_status"],
      "reservation_hold_ids_by_status" => summary["reservation_hold_ids_by_status"],
      "reservation_hold_ids_by_reserved_by" => summary["reservation_hold_ids_by_reserved_by"],
      "reservation_hold_ids_by_required_import_action" =>
        summary["reservation_hold_ids_by_required_import_action"],
      "reservation_hold_ids_by_direction" => summary["reservation_hold_ids_by_direction"],
      "reservation_hold_contact_ids_by_import_status" =>
        summary["reservation_hold_contact_ids_by_import_status"],
      "reservation_hold_contact_ids_by_expiration_status" =>
        summary["reservation_hold_contact_ids_by_expiration_status"],
      "reservation_hold_contact_ids_by_direction" =>
        summary["reservation_hold_contact_ids_by_direction"],
      "review_contact_ids" => summary["review_contact_ids"],
      "assumptions" => summary["assumptions"]
    }
    |> put_provenance(summary)
  end

  defp put_provenance(report, summary) do
    case summary["provenance"] do
      nil -> report
      provenance -> Map.put(report, "provenance", provenance)
    end
    |> compact_map()
  end
end
