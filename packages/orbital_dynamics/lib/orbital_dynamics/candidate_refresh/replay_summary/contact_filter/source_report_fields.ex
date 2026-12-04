defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactFilter.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactFilter.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "contact_filter_report"
  @prefix "source_report_contact_filter_"

  @pressure_fields ~w(
    branch_local_contact_filter_pressure branch_local_candidate_suppression_pressure
    branch_local_invalid_contact_input_pressure branch_local_station_suppression_pressure
  )

  @station_id_maps for ids <-
                         ~w(contact_ids station_calendar_entry_ids station_calendar_provider_entry_ids station_reservation_ids),
                       grouping <- ~w(ground_station availability status),
                       do: "station_suppression_#{ids}_by_#{grouping}"

  @summary_fields [
                    {"contract", :field, "contract"},
                    {"count", :identity_count, "count"},
                    {"row_count", :identity_count, "row_count"},
                    {"paths", :identity_field, "paths"},
                    {"suppressed_candidate_count", :count, "suppressed_candidate_count"},
                    {"invalid_contact_input_count", :count, "invalid_contact_input_count"},
                    {"invalid_contact_input_ids", :merge_string_lists,
                     "invalid_contact_input_ids"},
                    {"suppressed_reason_counts", :merge_count_maps, "suppressed_reason_counts"},
                    {"contact_ids_by_suppressed_reason", :merge_string_list_maps,
                     "contact_ids_by_suppressed_reason"},
                    {"direction_counts", :merge_count_maps, "direction_counts"},
                    {"directions", :field, "directions"},
                    {"contact_ids_by_direction", :merge_string_list_maps,
                     "contact_ids_by_direction"},
                    {"direction_routing", :field, "direction_routing"},
                    {"station_suppression_count", :count, "station_suppression_count"}
                  ] ++
                    for(
                      grouping <- ~w(ground_station availability status),
                      do:
                        {"station_suppression_#{grouping}_counts", :merge_count_maps,
                         "station_suppression_#{grouping}_counts"}
                    ) ++ Enum.map(@station_id_maps, &{&1, :merge_string_list_maps, &1})

  def source_report_summary_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.contact_filter_report",
        "contact_filter_source_report_provenance_only"
      )

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
