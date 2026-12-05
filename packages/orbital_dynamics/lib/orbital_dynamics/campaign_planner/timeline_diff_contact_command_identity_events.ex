defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffContactCommandIdentityEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffDownlinkFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityEvents

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCommandIdentityEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactCommandIdentityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactIdentityEventPayload

  def timeline_diff_changed_contact_identity_pressure_row?(row) do
    row["diff_status"] == "changed" and
      (TimelineDiffDownlinkFeedbackEvents.downlink?(row) or
         TimelineDiffContactFeedbackEvents.contact?(row)) and
      TimelineDiffContactCommandIdentityFields.contact_identity_mismatch?(row) and
      not TimelineDiffContactFeedbackEvents.gap?(row) and
      not TimelineDiffLinkQualityEvents.timeline_diff_changed_link_quality_gap?(row)
  end

  def timeline_diff_changed_contact_identity_events(row, source_path) do
    if timeline_diff_changed_contact_identity_pressure_row?(row) do
      [TimelineDiffContactIdentityEventPayload.build(row, source_path)]
    else
      []
    end
  end

  def timeline_diff_changed_command_identity_pressure_row?(row) do
    TimelineDiffCommandIdentityEvents.timeline_diff_changed_command_identity_pressure_row?(row)
  end

  def timeline_diff_changed_command_identity_events(row, source_path) do
    TimelineDiffCommandIdentityEvents.timeline_diff_changed_command_identity_events(
      row,
      source_path
    )
  end
end
