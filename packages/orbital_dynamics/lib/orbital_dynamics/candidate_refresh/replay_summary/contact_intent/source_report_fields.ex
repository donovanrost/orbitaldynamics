defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactIntent.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactIntent.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @family "contact_intent"
  @prefix "source_report_contact_intent_"

  @pressure_fields ~w(
    branch_local_contact_intent_pressure branch_local_station_feedback_pressure
    branch_local_capacity_pack_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"capacity_pack_required_contact_count", :count, "capacity_pack_required_contact_count"},
    {"capacity_pack_required_capacity_fraction", :numeric_sum,
     "capacity_pack_required_capacity_fraction"},
    {"required_capacity_fraction_source_counts", :merge_count_maps,
     "required_capacity_fraction_source_counts"},
    {"required_capacity_fraction_contact_ids_by_source", :merge_string_list_maps,
     "required_capacity_fraction_contact_ids_by_source"},
    {"capacity_pack_contact_ids_by_ground_station", :merge_string_list_maps,
     "capacity_pack_contact_ids_by_ground_station"},
    {"capacity_pack_contact_ids_by_direction", :merge_string_list_maps,
     "capacity_pack_contact_ids_by_direction"},
    {"contact_ids_by_ground_station", :merge_string_list_maps, "contact_ids_by_ground_station"},
    {"directions", :field, "directions"},
    {"direction_counts", :merge_count_maps, "direction_counts"},
    {"contact_ids_by_direction", :merge_string_list_maps, "contact_ids_by_direction"},
    {"direction_routing", :field, "direction_routing"},
    {"station_feedback_count", :count, "station_feedback_count"},
    {"station_calendar_status_counts", :merge_count_maps, "station_calendar_status_counts"},
    {"cadence_import_status_counts", :merge_count_maps, "cadence_import_status_counts"},
    {"policy_classification_counts", :merge_count_maps, "policy_classification_counts"},
    {"capacity_pack_required_capacity_fraction_by_ground_station", :merge_numeric_maps,
     "capacity_pack_required_capacity_fraction_by_ground_station"},
    {"capacity_pack_required_capacity_fraction_by_direction", :merge_numeric_maps,
     "capacity_pack_required_capacity_fraction_by_direction"},
    {"capacity_pack_required_capacity_fraction_by_direction_and_ground_station",
     :merge_nested_numeric_maps,
     "capacity_pack_required_capacity_fraction_by_direction_and_ground_station"},
    {"capacity_pack_contact_ids_by_direction_and_ground_station", :merge_nested_string_list_maps,
     "capacity_pack_contact_ids_by_direction_and_ground_station"},
    {"contact_ids_by_direction_and_ground_station", :merge_nested_string_list_maps,
     "contact_ids_by_direction_and_ground_station"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.contact_intent",
        "contact_intent_source_report_provenance_only"
      )

    source_reports
    |> SourceReportProjection.project(@family, @prefix, @summary_fields)
    |> Map.merge(Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)}))
    |> ValueEncoding.compact_nil_values()
  end
end
