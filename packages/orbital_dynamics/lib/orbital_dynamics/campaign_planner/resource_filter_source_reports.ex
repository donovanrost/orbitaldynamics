defmodule OrbitalDynamics.CampaignPlanner.ResourceFilterSourceReports do
  @moduledoc false

  # Resource filter reports and summaries.

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def reports(mission_state), do: SourceEntries.mission_state(:resource_filter, mission_state)
  def prior_plan_reports(prior_plan), do: SourceEntries.prior_plan(:resource_filter, prior_plan)
end
