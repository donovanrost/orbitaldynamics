defmodule OrbitalDynamics.CampaignPlanner.ContactIntentSourceReports do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def prior_plan_rows_with_source(prior_plan),
    do: SourceEntries.prior_plan(:contact_intent, prior_plan)

  def mission_state_rows_with_source(mission_state),
    do: SourceEntries.mission_state(:contact_intent, mission_state)

  def prior_plan_summaries_with_source(prior_plan),
    do: SourceEntries.prior_plan(:contact_intent_summary, prior_plan)

  def mission_state_summaries_with_source(mission_state),
    do: SourceEntries.mission_state(:contact_intent_summary, mission_state)
end
