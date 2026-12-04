defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ProviderCounteroffer.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ProviderCounteroffer
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "provider_counteroffer_report"
  @prefix "source_report_provider_counteroffer_"

  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_counteroffer_pressure", "branch_local_counteroffer_pressure"},
    {"branch_local_review_pressure", "branch_local_counteroffer_review_pressure"},
    {"branch_local_cost_pressure", "branch_local_counteroffer_cost_pressure"},
    {"branch_local_timing_pressure", "branch_local_counteroffer_timing_pressure"},
    {"branch_local_lock_pressure", "branch_local_counteroffer_lock_pressure"},
    {"branch_local_import_readiness_pressure",
     "branch_local_counteroffer_import_readiness_pressure"},
    {"branch_local_plan_impact_pressure", "branch_local_plan_impact_pressure"}
  ]

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"reviewable_count", :count, "reviewable_count"},
    {"cost_delta_count", :count, "counteroffer_cost_delta_count"},
    {"cost_delta_total", :numeric_sum, "counteroffer_cost_delta_total"},
    {"timing_shift_count", :count, "counteroffer_timing_shift_count"},
    {"start_delta_count", :count, "counteroffer_start_delta_count"},
    {"end_delta_count", :count, "counteroffer_end_delta_count"},
    {"duration_delta_count", :count, "counteroffer_duration_delta_count"},
    {"lock_deadline_count", :count, "counteroffer_lock_deadline_count"},
    {"earliest_lock_deadline_s", :numeric_min, "earliest_counteroffer_lock_deadline_s"},
    {"status_counts", :merge_count_maps, "counteroffer_status_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"review_summary_count", :count, "review_summary_count"},
    {"review_status_counts", :merge_count_maps, "counteroffer_review_status_counts"},
    {"negotiation_state_counts", :merge_count_maps, "counteroffer_negotiation_state_counts"},
    {"import_readiness_summary_count", :count, "import_readiness_summary_count"},
    {"import_readiness_status_counts", :merge_count_maps, "import_readiness_status_counts"},
    {"import_classification_counts", :merge_count_maps, "import_classification_counts"},
    {"import_status_counts", :merge_count_maps, "provider_counteroffer_import_status_counts"},
    {"lock_deadline_status_counts", :merge_count_maps,
     "counteroffer_lock_deadline_status_counts"},
    {"counteroffer_ids_by_import_status", :merge_string_list_maps,
     "counteroffer_ids_by_import_status"},
    {"counteroffer_ids_by_required_import_action", :merge_string_list_maps,
     "counteroffer_ids_by_required_import_action"},
    {"counteroffer_ids_by_lock_deadline_status", :merge_string_list_maps,
     "counteroffer_ids_by_lock_deadline_status"},
    {"review_counteroffer_ids", :merge_string_lists, "review_counteroffer_ids"},
    {"no_import_required_counteroffer_ids", :merge_string_lists,
     "no_import_required_counteroffer_ids"},
    {"plan_impact_summary_count", :count, "plan_impact_summary_count"},
    {"plan_impact_status_counts", :merge_count_maps, "plan_impact_status_counts"},
    {"affected_station_calendar_entry_ids", :merge_string_lists,
     "affected_station_calendar_entry_ids"},
    {"affected_provider_entry_ids", :merge_string_lists, "affected_provider_entry_ids"},
    {"impact_counteroffer_ids", :merge_string_lists, "impact_counteroffer_ids"},
    {"timing_shift_counteroffer_ids", :merge_string_lists, "timing_shift_counteroffer_ids"},
    {"cost_delta_counteroffer_ids", :merge_string_lists, "cost_delta_counteroffer_ids"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> ProviderCounteroffer.summary(
        "candidate_refresh.source_report_provenance.provider_counteroffer_report",
        "provider_counteroffer_source_report_provenance_only"
      )

    Map.new(@pressure_fields, fn {suffix, field} ->
      {@prefix <> suffix, Map.get(summary, field)}
    end)
  end

  def source_report_summary_fields(source_reports) do
    source_reports
    |> source_report_fields()
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
