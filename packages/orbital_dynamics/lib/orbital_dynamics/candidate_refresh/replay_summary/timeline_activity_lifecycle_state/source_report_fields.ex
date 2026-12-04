defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityLifecycleState.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityLifecycleState.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_activity_lifecycle_state"
  @prefix "source_report_timeline_activity_lifecycle_state_"

  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_timeline_activity_lifecycle_state_pressure",
     "branch_local_timeline_activity_lifecycle_state_pressure"},
    {"branch_local_review_pressure", "branch_local_activity_lifecycle_review_pressure"},
    {"branch_local_action_pressure", "branch_local_activity_lifecycle_action_pressure"},
    {"branch_local_routing_pressure", "branch_local_activity_lifecycle_routing_pressure"}
  ]

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"review_required_count", :count, "review_required_count"},
    {"invalid_activity_input_count", :count, "invalid_activity_input_count"},
    {"transition_application_provenance_count", :count,
     "transition_application_provenance_count"},
    {"action_routing", :field, "action_routing"}
  ]

  # Every summary count map is merged across reports under its own name.
  @count_map_fields for field <- Summary.count_map_fields(),
                        do: {field, :merge_count_maps, field}

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_activity_lifecycle_state",
        "timeline_activity_lifecycle_state_source_report_provenance_only"
      )

    @pressure_fields
    |> Map.new(fn {suffix, field} -> {@prefix <> suffix, Map.get(summary, field)} end)
    |> Map.merge(
      SourceReportProjection.project(
        source_reports,
        @family,
        @prefix,
        @summary_fields ++ @count_map_fields
      )
    )
  end
end
