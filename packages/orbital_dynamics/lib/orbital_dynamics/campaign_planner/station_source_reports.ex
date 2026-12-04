defmodule OrbitalDynamics.CampaignPlanner.StationSourceReports do
  @moduledoc false

  # Station calendar and reservation reports and their precedence, review,
  # hold and hold import readiness summaries. A source report input with no
  # direct report falls back to the key-stringified mission state's result
  # artifacts; a source summary also takes both keys' result artifact
  # summaries.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @calendar_keys ["source_station_calendar_report", "station_calendar_report"]
  @reservation_keys ["source_station_reservation_report", "station_reservation_report"]
  @precedence_keys [
    "source_station_calendar_precedence_summary",
    "station_calendar_precedence_summary"
  ]
  @review_keys [
    "source_station_reservation_review_summary",
    "station_reservation_review_summary"
  ]
  @hold_keys ["source_station_reservation_hold_summary", "station_reservation_hold_summary"]
  @hold_import_readiness_keys [
    "source_station_reservation_hold_import_readiness_summary",
    "station_reservation_hold_import_readiness_summary"
  ]

  def station_calendar_reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @calendar_keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @calendar_keys)
  end

  def prior_plan_station_calendar_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @calendar_keys) ++
      Collection.embedded(prior_plan, "prior_plan", @calendar_keys)
  end

  def station_calendar_precedence_summaries(mission_state, key) when key in @precedence_keys,
    do: summaries(mission_state, key, @precedence_keys)

  def station_reservation_review_summaries(mission_state, key) when key in @review_keys,
    do: direct(mission_state, key)

  def station_reservation_hold_summaries(mission_state, key) when key in @hold_keys,
    do: summaries(mission_state, key, @hold_keys)

  def station_reservation_hold_import_readiness_summaries(mission_state, key)
      when key in @hold_import_readiness_keys,
      do: summaries(mission_state, key, @hold_import_readiness_keys)

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      [
        {"source_station_calendar_report", &source_input(&1, @calendar_keys)},
        {"station_calendar_report", &direct(&1, "station_calendar_report")}
      ] ++
        for(key <- @precedence_keys, do: {key, &station_calendar_precedence_summaries(&1, key)}) ++
        [
          {"source_station_reservation_report", &source_input(&1, @reservation_keys)},
          {"station_reservation_report", &direct(&1, "station_reservation_report")}
        ] ++
        for(key <- @review_keys, do: {key, &station_reservation_review_summaries(&1, key)}) ++
        for(key <- @hold_keys, do: {key, &station_reservation_hold_summaries(&1, key)}) ++
        for(
          key <- @hold_import_readiness_keys,
          do: {key, &station_reservation_hold_import_readiness_summaries(&1, key)}
        )
    )
  end

  defp summaries(mission_state, source_key, [source_key | _keys] = keys) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", [source_key]) ++
      Collection.embedded(mission_state, "mission_state", keys)
  end

  defp summaries(mission_state, canonical_key, _keys), do: direct(mission_state, canonical_key)

  defp source_input(mission_state, [source_key | _keys] = keys) do
    mission_state
    |> direct(source_key)
    |> Collection.or_else(fn ->
      Collection.embedded(Collection.stringify(mission_state), "mission_state", keys)
    end)
  end

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])
end
