defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineFeedback.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineFeedback.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_feedback_report"
  @prefix "source_report_timeline_feedback_"

  # Output suffixes, equal to the replay-summary pressure field names.
  @pressure_fields ~w(
    branch_local_timeline_feedback_pressure branch_local_feedback_input_pressure
    branch_local_activity_routing_pressure branch_local_match_review_pressure
    branch_local_import_review_pressure branch_local_station_reservation_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"cadence_import_status_counts", :merge_count_maps, "cadence_import_status_counts"},
    {"activity_id_counts", :merge_count_maps, "activity_id_counts"}
  ]

  def source_report_summary_fields(source_reports) do
    pressure = source_reports |> Map.get(@family, %{}) |> Summary.pressure_fields()

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(pressure, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
