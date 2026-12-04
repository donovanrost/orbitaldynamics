defmodule OrbitalDynamics.CampaignPlanner.ContactFilterSourceReports do
  @moduledoc false

  # contact_filter_report.v1 reports of a mission state or prior plan.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @keys ["source_contact_filter_report", "contact_filter_report"]

  def reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @keys)
  end

  def reports(mission_state, key) when key in @keys,
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])

  def candidate_refresh_source_inputs(mission_state),
    do:
      Collection.candidate_refresh_inputs(
        mission_state,
        for(key <- @keys, do: {key, &reports(&1, key)})
      )

  def prior_plan_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @keys) ++
      Collection.embedded(prior_plan, "prior_plan", @keys)
  end
end
