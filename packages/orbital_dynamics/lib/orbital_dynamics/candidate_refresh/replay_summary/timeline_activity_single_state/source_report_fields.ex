defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivitySingleState.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivitySingleState.Selection
  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivitySingleState.Summary

  def source_report_fields(
        refresh_or_artifact,
        source_reports,
        family,
        contract,
        source_model
      ) do
    state_summary =
      Selection.selected_source_report_summary(
        refresh_or_artifact,
        source_reports,
        contract,
        source_model
      ) || %{}

    %{
      "contract" => Summary.contract(state_summary),
      "count" => Summary.summary_integer(state_summary, "count"),
      "row_count" => Summary.summary_integer(state_summary, "row_count"),
      "paths" => Map.get(state_summary, "paths", [])
    }
    |> Map.merge(Summary.count_fields(state_summary))
    |> Map.merge(Summary.state_fields(state_summary, true))
    |> Map.new(fn {field, value} -> {"source_report_#{family}_#{field}", value} end)
  end

  def source_report_pressure_fields(
        refresh_or_artifact,
        source_reports,
        family,
        contract,
        source_model,
        _application_boundary,
        _authority_boundary
      ) do
    state_summary =
      Selection.selected_source_report_summary(
        refresh_or_artifact,
        source_reports,
        contract,
        source_model
      ) || %{}

    pressure = Summary.pressure_fields(state_summary, family)

    # {source-report suffix, replay summary field}
    [
      {"branch_local_#{family}_pressure", "branch_local_#{family}_pressure"},
      {"branch_local_review_pressure", "branch_local_#{family}_review_pressure"},
      {"branch_local_action_pressure", "branch_local_#{family}_action_pressure"},
      {"branch_local_routing_pressure", "branch_local_#{family}_routing_pressure"}
    ]
    |> Map.new(fn {suffix, field} ->
      {"source_report_#{family}_#{suffix}", Map.get(pressure, field)}
    end)
  end
end
