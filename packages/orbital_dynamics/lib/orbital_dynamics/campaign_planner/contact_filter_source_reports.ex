defmodule OrbitalDynamics.CampaignPlanner.ContactFilterSourceReports do
  @moduledoc false

  # contact_filter_report.v2 reports of a mission state or prior plan.

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def reports(mission_state), do: SourceEntries.mission_state(:contact_filter, mission_state)
  def prior_plan_reports(prior_plan), do: SourceEntries.prior_plan(:contact_filter, prior_plan)
end
