defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityState.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityState.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_activity_state"
  @prefix "source_report_timeline_activity_state_"

  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_timeline_activity_state_pressure",
     "branch_local_timeline_activity_state_pressure"},
    {"branch_local_review_pressure", "branch_local_activity_state_review_pressure"},
    {"branch_local_action_pressure", "branch_local_activity_state_action_pressure"},
    {"branch_local_routing_pressure", "branch_local_activity_state_routing_pressure"}
  ]

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"review_required_count", :count, "review_required_count"},
    {"invalid_activity_input_count", :count, "invalid_activity_input_count"},
    {"source_summary_model_counts", :merge_count_maps, "source_summary_model_counts"},
    {"source_summary_schema_contract_counts", :merge_count_maps,
     "source_summary_schema_contract_counts"},
    {"invalid_activity_input_reason_counts", :merge_count_maps,
     "invalid_activity_input_reason_counts"},
    {"state_status_counts", :merge_count_maps, "state_status_counts"},
    {"transition_decision_counts", :merge_count_maps, "transition_decision_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"import_action_counts", :merge_count_maps, "import_action_counts"},
    {"activity_id_counts", :merge_count_maps, "activity_id_counts"},
    {"timeline_id_counts", :merge_count_maps, "timeline_id_counts"},
    {"review_activity_id_counts", :merge_count_maps, "review_activity_id_counts"},
    {"action_routing", :field, "action_routing"}
  ]

  def source_report_summary_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_activity_state",
        "timeline_activity_state_source_report_provenance_only"
      )

    source_reports
    |> SourceReportProjection.project(@family, @prefix, @summary_fields)
    |> Map.merge(
      Map.new(@pressure_fields, fn {suffix, field} ->
        {@prefix <> suffix, Map.get(summary, field)}
      end)
    )
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end
end
