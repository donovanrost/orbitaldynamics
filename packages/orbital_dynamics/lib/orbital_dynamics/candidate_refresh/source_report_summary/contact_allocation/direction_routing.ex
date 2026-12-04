defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactAllocation.DirectionRouting do
  @moduledoc false
  # Routes a contact allocation summary by contact direction: for each direction, the
  # allocation, station pressure, reservation conflict and provider reservation
  # contacts (and counts) that go that way.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactAllocation.{
    ProviderReservationReport,
    Report,
    ReservationConflictCorrelation,
    ReservationConflictReport,
    StationPressureReport,
    StationPressureRoutingCorrelation
  }

  alias __MODULE__.Correlation

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, merge_count_maps: 1, merge_string_list_maps: 1]

  # Direction-keyed inputs: {field, merge, report reader}, in reading order.
  @input_fields [
    {:direction_counts, :counts, &Report.direction_counts/1},
    {:contact_ids_by_direction, :ids, &Report.contact_ids_by_direction/1},
    {:station_pressure_direction_counts, :counts, &StationPressureReport.direction_counts/1},
    {:station_pressure_contact_ids_by_direction, :ids,
     &StationPressureReport.contact_ids_by_direction/1},
    {:reservation_conflict_direction_counts, :counts,
     &ReservationConflictReport.direction_counts/1},
    {:reservation_conflict_contact_ids_by_direction, :ids,
     &ReservationConflictReport.contact_ids_by_direction/1},
    {:provider_reservation_no_request_contact_ids_by_direction, :ids,
     &ProviderReservationReport.no_request_contact_ids_by_direction/1},
    {:provider_reservation_request_contact_ids_by_direction, :ids,
     &ProviderReservationReport.request_contact_ids_by_direction/1},
    {:provider_reservation_review_contact_ids_by_direction, :ids,
     &ProviderReservationReport.review_contact_ids_by_direction/1}
  ]

  # Route entry fields: {entry field, input field, default}. Directions are the keys
  # of the contact id inputs.
  @route_fields [
    {"contact_count", :direction_counts, nil},
    {"contact_ids", :contact_ids_by_direction, []},
    {"station_pressure_contact_count", :station_pressure_direction_counts, nil},
    {"station_pressure_contact_ids", :station_pressure_contact_ids_by_direction, []},
    {"reservation_conflict_contact_count", :reservation_conflict_direction_counts, nil},
    {"reservation_conflict_contact_ids", :reservation_conflict_contact_ids_by_direction, []},
    {"provider_reservation_no_request_contact_ids",
     :provider_reservation_no_request_contact_ids_by_direction, []},
    {"provider_reservation_request_contact_ids",
     :provider_reservation_request_contact_ids_by_direction, []},
    {"provider_reservation_review_contact_ids",
     :provider_reservation_review_contact_ids_by_direction, []}
  ]

  @route_identity_fields Enum.map(@input_fields, &elem(&1, 0)) --
                           [
                             :direction_counts,
                             :station_pressure_direction_counts,
                             :reservation_conflict_direction_counts
                           ]

  # Kept as given by a summary (not derived from it) when present.
  @explicit_count_fields [
    :reservation_conflict_direction_counts,
    :station_pressure_direction_counts
  ]

  @doc "The direction routing of raw contact allocation reports."
  def fields(reports), do: reports |> input_values() |> route_values()

  def fields_from_summary(summary) when is_map(summary) do
    summary
    |> direction_fields_from_summary()
    |> Map.get("direction_routing")
  end

  def fields_from_summary(_summary), do: nil

  @doc "Correlated direction counts, contact ids by direction and routing of a summary."
  def direction_fields_from_summary(summary) when is_map(summary) do
    fields =
      summary
      |> StationPressureRoutingCorrelation.fields()
      |> ReservationConflictCorrelation.fields()
      |> summary_input_values()

    direction_counts = fields |> Keyword.get(:direction_counts) |> Correlation.direction_counts()

    contact_ids_by_direction =
      Correlation.contact_ids_by_direction(
        direction_counts,
        Keyword.get(fields, :contact_ids_by_direction)
      )

    correlated_fields =
      fields
      |> Keyword.put(:direction_counts, direction_counts)
      |> Keyword.put(:contact_ids_by_direction, contact_ids_by_direction)

    %{
      "direction_counts" => non_empty_map(direction_counts),
      "contact_ids_by_direction" => contact_ids_by_direction,
      "direction_routing" => route_values(correlated_fields)
    }
  end

  def direction_fields_from_summary(_summary) do
    %{
      "direction_counts" => nil,
      "contact_ids_by_direction" => nil,
      "direction_routing" => nil
    }
  end

  defp input_values(reports) do
    Enum.map(@input_fields, fn
      {field, :counts, reader} -> {field, reports |> Enum.map(reader) |> merge_count_maps()}
      {field, :ids, reader} -> {field, reports |> Enum.map(reader) |> merge_string_list_maps()}
    end)
  end

  # A summary read as a report, preferring the summary's own maps.
  defp summary_input_values(summary) do
    [summary]
    |> input_values()
    |> Enum.map(fn {field, derived_value} ->
      {field, summary_value(field, Map.get(summary, Atom.to_string(field)), derived_value)}
    end)
  end

  defp summary_value(field, explicit_value, _derived) when field in @explicit_count_fields,
    do: explicit_value

  defp summary_value(_field, %{} = explicit_value, _derived), do: explicit_value
  defp summary_value(_field, _explicit_value, derived_value), do: derived_value

  defp route_values(fields) do
    field_maps =
      Map.new(@input_fields, fn {field, _merge, _reader} ->
        {field, fields |> Keyword.get(field) |> map_or_empty()}
      end)

    @route_identity_fields
    |> Enum.flat_map(&(field_maps |> Map.fetch!(&1) |> Map.keys()))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn direction ->
      entry =
        Map.new(@route_fields, fn {entry_field, field, default} ->
          {entry_field, field_maps |> Map.fetch!(field) |> Map.get(direction, default)}
        end)

      {direction, compact_map(entry)}
    end)
    |> non_empty_map()
  end

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
