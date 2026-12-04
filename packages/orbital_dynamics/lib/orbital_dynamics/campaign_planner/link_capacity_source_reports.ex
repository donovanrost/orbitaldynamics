defmodule OrbitalDynamics.CampaignPlanner.LinkCapacitySourceReports do
  @moduledoc false

  # Link capacity reports and relay data path summaries.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @report_keys ["link_capacity_report", "source_link_capacity_report"]
  @summary_keys [
    "link_capacity_summary",
    "relay_data_path_summary",
    "source_link_capacity_summary",
    "source_relay_data_path_summary"
  ]
  @keys [
    "source_link_capacity_report",
    "link_capacity_report",
    "source_relay_data_path_summary",
    "relay_data_path_summary"
  ]

  def reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Collection.embedded(mission_state, "mission_state", @keys)
  end

  def reports(mission_state, key), do: direct(mission_state, key, @report_keys)

  def prior_plan_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @keys) ++
      Collection.embedded(prior_plan, "prior_plan", @keys)
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @report_keys, do: {key, &reports(&1, key)}) ++
        for(key <- @summary_keys, do: {key, &summaries(&1, key)})
    )
  end

  def summaries(mission_state, key), do: direct(mission_state, key, @summary_keys)

  defp direct(mission_state, key, keys) do
    if key in keys,
      do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key]),
      else: []
  end
end
