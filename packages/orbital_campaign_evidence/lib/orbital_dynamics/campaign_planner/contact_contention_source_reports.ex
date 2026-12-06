defmodule OrbitalDynamics.CampaignPlanner.ContactContentionSourceReports do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def contention_reports(mission_state),
    do: SourceEntries.mission_state(:contact_contention, mission_state)

  def resolution_reports(mission_state),
    do: SourceEntries.mission_state(:contact_contention_resolution, mission_state)

  def prior_resolution_reports(prior_plan),
    do: SourceEntries.prior_plan(:contact_contention_resolution, prior_plan)
end
