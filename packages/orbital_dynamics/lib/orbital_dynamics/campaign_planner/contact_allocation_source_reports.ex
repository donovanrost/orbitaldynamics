defmodule OrbitalDynamics.CampaignPlanner.ContactAllocationSourceReports do
  @moduledoc false

  # Contact allocation reports and their pressure summaries.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @keys ["source_contact_allocation_report", "contact_allocation_report"]

  # Source summary key => canonical summary key; a source summary also takes
  # both keys' result artifact summaries.
  @summary_pairs [
    {"source_contact_allocation_summary", "contact_allocation_summary"},
    {"source_contact_allocation_station_pressure_summary",
     "contact_allocation_station_pressure_summary"},
    {"source_contact_allocation_reservation_conflict_summary",
     "contact_allocation_reservation_conflict_summary"},
    {"source_contact_allocation_capacity_pack_summary",
     "contact_allocation_capacity_pack_summary"},
    {"source_contact_allocation_provider_reservation_request_summary",
     "contact_allocation_provider_reservation_request_summary"}
  ]
  @summary_keys Enum.flat_map(@summary_pairs, &Tuple.to_list/1)

  def reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @keys)
  end

  def reports(mission_state, key) when key in @keys,
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])

  def prior_plan_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @keys) ++
      Collection.embedded(prior_plan, "prior_plan", @keys)
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @keys, do: {key, &reports(&1, key)}) ++
        for(key <- @summary_keys, do: {key, &summaries(&1, key)})
    )
  end

  # Any other key is read as a canonical summary key.
  def summaries(mission_state, key) do
    mission_state = Collection.stringified(mission_state)

    case List.keyfind(@summary_pairs, key, 0) do
      {source_key, canonical_key} ->
        Collection.direct(mission_state, "mission_state", [source_key]) ++
          Collection.embedded(mission_state, "mission_state", [source_key, canonical_key])

      nil ->
        Collection.direct(mission_state, "mission_state", [key])
    end
  end

  def pressure_summaries(mission_state),
    do: Enum.flat_map(@summary_keys, &summaries(mission_state, &1))

  def prior_plan_pressure_summaries(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @summary_keys) ++
      Collection.embedded(prior_plan, "prior_plan", @summary_keys)
  end
end
