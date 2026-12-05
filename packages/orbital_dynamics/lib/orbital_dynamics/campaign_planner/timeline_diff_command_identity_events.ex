defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffCommandIdentityEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCommandFeedbackEvents

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCommandIdentityEventPayload
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactCommandIdentityFields

  def timeline_diff_changed_command_identity_pressure_row?(row) do
    row["diff_status"] == "changed" and
      TimelineDiffCommandFeedbackEvents.command?(row) and
      TimelineDiffContactCommandIdentityFields.command_identity_mismatch?(row) and
      not TimelineDiffCommandFeedbackEvents.gap?(row)
  end

  def timeline_diff_changed_command_identity_events(row, source_path) do
    if timeline_diff_changed_command_identity_pressure_row?(row) do
      [TimelineDiffCommandIdentityEventPayload.build(row, source_path)]
    else
      []
    end
  end
end
