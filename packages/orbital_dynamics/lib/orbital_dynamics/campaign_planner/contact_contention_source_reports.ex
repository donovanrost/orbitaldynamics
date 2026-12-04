defmodule OrbitalDynamics.CampaignPlanner.ContactContentionSourceReports do
  @moduledoc false

  # Contact contention reports, their resolution reports and summaries.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @contention_keys ["source_contact_contention_report", "contact_contention_report"]
  @resolution_keys [
    "source_contact_contention_resolution_report",
    "contact_contention_resolution_report"
  ]
  @summary_keys [
    "contact_contention_resolution_summary",
    "source_contact_contention_resolution_summary"
  ]

  def contention_reports(mission_state),
    do: mission_state_reports(mission_state, @contention_keys)

  def resolution_reports(mission_state),
    do: mission_state_reports(mission_state, @resolution_keys)

  def prior_resolution_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @resolution_keys) ++
      Collection.embedded(prior_plan, "prior_plan", @resolution_keys)
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @contention_keys ++ @resolution_keys, do: {key, &reports(&1, key)}) ++
        for(key <- @summary_keys, do: {key, &summaries(&1, key)})
    )
  end

  def reports(mission_state, key),
    do: direct(mission_state, key, @contention_keys ++ @resolution_keys)

  def summaries(mission_state, key), do: direct(mission_state, key, @summary_keys)

  defp mission_state_reports(mission_state, keys) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", keys) ++
      Collection.embedded(mission_state, "mission_state", keys)
  end

  defp direct(mission_state, key, keys) do
    if key in keys,
      do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key]),
      else: []
  end
end
