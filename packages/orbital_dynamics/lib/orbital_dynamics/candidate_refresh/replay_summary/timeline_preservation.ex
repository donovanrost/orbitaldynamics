defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePreservation do
  @moduledoc false

  alias __MODULE__.ReplayInput
  alias __MODULE__.Summary

  @prefix "source_report_timeline_preservation_"

  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_timeline_preservation_pressure",
     "branch_local_timeline_preservation_pressure"},
    {"branch_local_review_pressure", "branch_local_timeline_preservation_review_pressure"},
    {"branch_local_record_pressure", "branch_local_timeline_preservation_record_pressure"},
    {"branch_local_action_pressure", "branch_local_timeline_preservation_action_pressure"},
    {"branch_local_routing_pressure", "branch_local_timeline_preservation_routing_pressure"}
  ]

  def source_report_flags(refresh_or_artifact) do
    summary = if ReplayInput.input?(refresh_or_artifact), do: summary(refresh_or_artifact)

    Map.new(@pressure_fields, fn {suffix, field} ->
      {@prefix <> suffix, if(summary, do: Map.get(summary, field), else: false)}
    end)
  end

  def summary(refresh_or_artifact) do
    Summary.summary(refresh_or_artifact)
  end
end
