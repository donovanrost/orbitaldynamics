defmodule OrbitalDynamics.CampaignPlanner.StationCalendarReviewRows do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    StationCalendarPressureBranches
  }

  @fields [
    "activity_id",
    "contact_id",
    "subject_id",
    "id",
    "scenario_id",
    "ground_station_id",
    "station_id",
    "station_availability",
    "availability",
    "station_calendar_status",
    "status",
    "starts_at_s",
    "ends_at_s",
    "overlap_starts_at_s",
    "overlap_ends_at_s",
    "capacity_fraction",
    "station_calendar_entry_id",
    "station_calendar_provider_id",
    "station_calendar_provider_entry_id",
    "station_calendar_directions",
    "station_calendar_overlap_count",
    "station_calendar_overlap_entry_ids",
    "station_calendar_overlap_availabilities",
    "station_calendar_entry_ambiguous",
    "station_calendar_ambiguous_entry_count",
    "station_calendar_ambiguous_entry_ids",
    "station_calendar_reservation_overlap_count",
    "station_calendar_reservation_ids",
    "station_calendar_reserved_by",
    "station_calendar_reservation_statuses",
    "station_calendar_trust_boundary_status",
    "station_contention_status",
    "station_reservation_match_status",
    "station_reservation_id",
    "station_reserved_by",
    "station_reservation_status",
    "trust_boundary",
    "provenance",
    "source_station_calendar_entry",
    "source_station_calendar_overlaps"
  ]

  def source(%{"source_station_calendar_review" => %{} = source} = row)
      when map_size(source) > 0,
      do: {row(source, row), "source_station_calendar_review"}

  def source(row), do: {row(row, row), "station_calendar_review"}

  def pressure_branches(
        %{"source_station_calendar_provider_contention" => %{} = provider_contention} = row,
        trust_boundary,
        source_prefix
      ) do
    provider_contention
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> Map.put("_source_report_trust_boundary", trust_boundary)
    |> StationCalendarPressureBranches.provider_contention_branch(
      "#{source_prefix}.source_station_calendar_provider_contention"
    )
  end

  def pressure_branches(row, trust_boundary, source_prefix) do
    {source, source_suffix} = source(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> Map.put("_source_report_trust_boundary", trust_boundary)
    |> StationCalendarPressureBranches.branch("#{source_prefix}.#{source_suffix}")
  end

  def row(source, row) do
    Enum.reduce(@fields, Encoding.stringify_keys(source), fn field, acc ->
      put_default_if_present(acc, field, row[field])
    end)
  end

  def review_row?(row) do
    (row["source_review_type"] == "station_calendar_review" or
       row["review_type"] == "station_calendar_review" or
       row["import_action"] == "review_station_calendar") and
      StationCalendarPressureBranches.event(row, "candidate") != nil
  end

  defp put_default_if_present(map, _field, value) when value in [nil, "", [], %{}], do: map

  defp put_default_if_present(map, field, value) do
    case Map.get(map, field) do
      existing when existing in [nil, ""] -> Map.put(map, field, value)
      _existing -> map
    end
  end
end
