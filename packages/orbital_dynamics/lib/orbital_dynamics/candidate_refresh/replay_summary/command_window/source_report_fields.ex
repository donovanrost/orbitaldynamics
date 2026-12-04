defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.CommandWindow.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.CommandWindow.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "command_window_report"
  @prefix "source_report_command_window_"

  # Output suffixes, equal to the replay-summary pressure field names.
  @pressure_fields ~w(
    branch_local_command_window_pressure branch_local_command_feedback_pressure
    branch_local_command_window_action_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"command_feedback_count", :count, "command_feedback_count"},
    {"input_keys", :merge_string_lists, "input_keys"},
    {"direction_counts", :merge_count_maps, "direction_counts"},
    {"activity_ids_by_direction", :merge_string_list_maps, "activity_ids_by_direction"},
    {"window_ids_by_direction", :merge_string_list_maps, "window_ids_by_direction"},
    {"direction_routing", :field, "direction_routing"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"}
  ]

  def source_report_fields(source_reports) do
    pressure = source_reports |> Map.get(@family, %{}) |> Summary.pressure_fields()

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(pressure, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
