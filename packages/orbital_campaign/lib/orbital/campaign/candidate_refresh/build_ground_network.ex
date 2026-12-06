defmodule Orbital.Campaign.CandidateRefresh.BuildGroundNetwork do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Families.Collect

  alias Orbital.Campaign.CandidateRefresh.{
    ContactIntentStationFeedback,
    ContactReportStationFeedback,
    StationCalendarReportStationFeedback,
    StationState
  }

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  alias Orbital.Contacts.GroundNetwork.StationCalendar

  def build(refresh) do
    raw_entries =
      ground_network_entries(Map.get(refresh, "ground_network")) ++
        ground_network_entries(Map.get(refresh, "station_calendar")) ++
        ground_network_entries(get_in(refresh, ["mission_state", "ground_network"])) ++
        ground_network_entries(get_in(refresh, ["mission_state", "station_calendar"])) ++
        ground_network_entries(get_in(refresh, ["accepted_planning_state", "ground_network"])) ++
        ground_network_entries(get_in(refresh, ["accepted_planning_state", "station_calendar"])) ++
        source_station_calendar_entries(refresh) ++
        source_contact_intent_entries(refresh) ++
        source_contact_filter_entries(refresh) ++
        source_contact_allocation_entries(refresh)

    provider_entries =
      station_calendar_provider_entries(Map.get(refresh, "station_calendar_provider")) ++
        station_calendar_provider_entries(
          get_in(refresh, ["mission_state", "station_calendar_provider"])
        ) ++
        station_calendar_provider_entries(
          get_in(refresh, ["accepted_planning_state", "station_calendar_provider"])
        )

    prefer_provider_station_calendar_entries(raw_entries, provider_entries)
  end

  defp ground_network_entries(entries) when is_list(entries) do
    entries
    |> Enum.map(&stringify_keys/1)
    |> Enum.map(&StationState.normalize_ground_network_station/1)
  end

  defp ground_network_entries(_entries), do: []

  defp stringify_keys(value), do: EncodedValue.value_with_keyword_maps(value)

  defp source_station_calendar_entries(refresh) do
    source_report_ground_network_entries(
      refresh,
      :source_station_calendar_reports,
      &StationCalendarReportStationFeedback.entries/1
    )
  end

  defp source_contact_intent_entries(refresh) do
    source_report_ground_network_entries(
      refresh,
      :source_contact_intents,
      &ContactIntentStationFeedback.entries/1
    )
  end

  defp source_contact_filter_entries(refresh) do
    source_report_ground_network_entries(
      refresh,
      :source_contact_filter_reports,
      &ContactReportStationFeedback.contact_filter_entries/1
    )
  end

  defp source_contact_allocation_entries(refresh) do
    source_report_ground_network_entries(
      refresh,
      :source_contact_allocation_reports,
      &ContactReportStationFeedback.contact_allocation_entries/1
    )
  end

  defp source_report_ground_network_entries(refresh, source_key, entries_fun) do
    refresh
    |> source_reports(source_key)
    |> then(entries_fun)
  end

  @source_families %{
    source_station_calendar_reports: :station_calendar,
    source_contact_intents: :contact_intent,
    source_contact_filter_reports: :contact_filter,
    source_contact_allocation_reports: :contact_allocation
  }

  defp source_reports(refresh, source_key),
    do: Collect.refresh_reports(Map.fetch!(@source_families, source_key), refresh)

  defp station_calendar_provider_entries(%{} = provider),
    do: StationCalendar.to_ground_network(provider)

  defp station_calendar_provider_entries(providers) when is_list(providers) do
    Enum.flat_map(providers, &station_calendar_provider_entries/1)
  end

  defp station_calendar_provider_entries(_provider), do: []

  defp prefer_provider_station_calendar_entries(raw_entries, []),
    do: raw_entries

  defp prefer_provider_station_calendar_entries(raw_entries, provider_entries) do
    provider_entry_ids =
      provider_entries
      |> Enum.flat_map(&station_calendar_explicit_entry_ids/1)
      |> MapSet.new()

    raw_entries
    |> Enum.reject(fn entry ->
      entry
      |> station_calendar_explicit_entry_ids()
      |> Enum.any?(&MapSet.member?(provider_entry_ids, &1))
    end)
    |> Kernel.++(provider_entries)
  end

  defp station_calendar_explicit_entry_ids(station) do
    station
    |> Map.take(["station_calendar_entry_id", "id", "provider_entry_id"])
    |> Map.values()
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp stable_id_or_nil(value), do: Encoding.stable_id_or_nil(value)
end
