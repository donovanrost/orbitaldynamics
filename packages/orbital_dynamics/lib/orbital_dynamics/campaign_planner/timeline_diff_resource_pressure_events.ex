defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffResourcePressureEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffResourceAvailabilityEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffResourceMarginEvents

  def timeline_diff_changed_resource_margin_pressure_row?(row, policy) do
    TimelineDiffResourceMarginEvents.timeline_diff_changed_resource_margin_pressure_row?(
      row,
      policy
    )
  end

  def timeline_diff_changed_resource_margin_events(row, source_path, policy) do
    TimelineDiffResourceMarginEvents.timeline_diff_changed_resource_margin_events(
      row,
      source_path,
      policy
    )
  end

  def timeline_diff_changed_resource_availability_pressure_row?(row) do
    TimelineDiffResourceAvailabilityEvents.timeline_diff_changed_resource_availability_pressure_row?(
      row
    )
  end

  def timeline_diff_changed_resource_availability_events(row, source_path) do
    TimelineDiffResourceAvailabilityEvents.timeline_diff_changed_resource_availability_events(
      row,
      source_path
    )
  end
end
