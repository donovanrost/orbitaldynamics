defmodule Orbital.CampaignEvidence.Families.StationCalendar.Summary do
  @moduledoc """
  The summary declaration of the `station_calendar_report.v2` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` and `__MODULE__.ProviderContention` read one
  report.
  """

  alias __MODULE__.ProviderContention
  alias __MODULE__.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  @ids ~w(contact_ids station_calendar_entry_ids station_reservation_ids)

  # `Report.grouped_values/3` fields as {identifier, grouping}, named
  # "<identifier>_by_<grouping>".
  @station_id_maps for(id <- @ids, do: {id, "reserved_by"}) ++
                     for(
                       id <- @ids,
                       grouping <- ~w(status ground_station availability),
                       do: {id, grouping}
                     )
  @station_capacity_maps for grouping <- ~w(status ground_station availability),
                             do: {"station_capacity_fractions", grouping}
  @station_direction_maps for id <- @ids ++ ["station_capacity_fractions"],
                              do: {id, "direction"}

  @precedence_count_maps ~w(applied_availability_counts overlap_availability_counts)
  @precedence_id_maps ~w(
    affected_contact_ids_by_applied_availability affected_contact_ids_by_overlap_availability
  )
  @reserved_under_higher_precedence_id_lists ~w(
    reserved_under_higher_precedence_contact_ids reserved_under_higher_precedence_reservation_ids
  )
  @reserved_under_higher_precedence_id_maps ~w(
    reserved_under_higher_precedence_contact_ids_by_applied_availability
    reserved_under_higher_precedence_contact_ids_by_reservation_status
    reserved_under_higher_precedence_contact_ids_by_reserved_by
    reserved_under_higher_precedence_reservation_ids_by_status
    reserved_under_higher_precedence_reservation_ids_by_reserved_by
  )

  @provider_contention_maps [
    {"provider_calendar_contention_provider_counts", :count_maps,
     &ProviderContention.provider_counts/1},
    {"provider_calendar_contention_ground_station_counts", :count_maps,
     &ProviderContention.ground_station_counts/1},
    {"provider_calendar_contention_direction_counts", :count_maps,
     &ProviderContention.direction_counts/1},
    {"provider_calendar_contention_provider_entry_ids_by_provider", :string_lists,
     &ProviderContention.provider_entry_ids_by_provider/1},
    {"provider_calendar_contention_provider_entry_ids_by_ground_station", :string_lists,
     &ProviderContention.provider_entry_ids_by_ground_station/1},
    {"provider_calendar_contention_provider_ids_by_direction", :string_lists,
     &ProviderContention.provider_ids_by_direction/1},
    {"provider_calendar_contention_group_ids_by_direction", :string_lists,
     &ProviderContention.group_ids_by_direction/1},
    {"provider_calendar_contention_source_entry_ids_by_direction", :string_lists,
     &ProviderContention.source_entry_ids_by_direction/1},
    {"provider_calendar_contention_provider_entry_ids_by_direction", :string_lists,
     &ProviderContention.provider_entry_ids_by_direction/1},
    {"provider_calendar_contention_capacity_fractions_by_provider", :numeric_lists,
     &ProviderContention.capacity_fractions_by_provider/1},
    {"provider_calendar_contention_capacity_fractions_by_ground_station", :numeric_lists,
     &ProviderContention.capacity_fractions_by_ground_station/1},
    {"provider_calendar_contention_capacity_fractions_by_direction", :numeric_lists,
     &ProviderContention.capacity_fractions_by_direction/1}
  ]

  # {route field, direction map field, default} of each `direction_routing` entry.
  @route_fields [
    {"contact_count", "direction_counts", nil},
    {"contact_ids", "contact_ids_by_direction", []},
    {"station_calendar_entry_ids", "station_calendar_entry_ids_by_direction", []},
    {"station_reservation_ids", "station_reservation_ids_by_direction", []},
    {"station_capacity_fractions", "station_capacity_fractions_by_direction", []},
    {"provider_contention_group_count", "provider_calendar_contention_direction_counts", nil},
    {"provider_contention_group_ids", "provider_calendar_contention_group_ids_by_direction", []},
    {"provider_contention_source_entry_ids",
     "provider_calendar_contention_source_entry_ids_by_direction", []},
    {"provider_contention_provider_ids", "provider_calendar_contention_provider_ids_by_direction",
     []},
    {"provider_contention_provider_entry_ids",
     "provider_calendar_contention_provider_entry_ids_by_direction", []},
    {"provider_contention_capacity_fractions",
     "provider_calendar_contention_capacity_fractions_by_direction", []}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:derived, "station_calendar_report.v2"},
        trust: {:report, [{:fun, &row_trust_boundaries/1}]}
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"affected_contact_count", :sum_count, &Report.affected_contact_count/1},
           {"reserved_by_counts", :count_maps, &Report.reserved_by_counts/1},
           {"station_calendar_status_counts", :count_maps, &Report.status_counts/1},
           {"affected_contact_ground_station_counts", :count_maps,
            &Report.affected_contact_ground_station_counts/1},
           {"affected_contact_availability_counts", :count_maps,
            &Report.affected_contact_availability_counts/1},
           {"direction_counts", :count_maps, &Report.direction_counts/1},
           {"provider_calendar_contention_group_count", :sum_count,
            &Report.provider_calendar_contention_group_count/1},
           {"reserved_under_higher_precedence_contact_count", :sum_count,
            &Report.reserved_under_higher_precedence_contact_count/1},
           {"precedence_review_status_counts", :count_maps, {:token, "precedence_review_status"}}
         ] ++
           grouped(@station_id_maps ++ @station_capacity_maps ++ @station_direction_maps) ++
           @provider_contention_maps ++
           for(
             field <- @precedence_count_maps,
             do: {field, :count_maps, &Map.get(&1, field, %{})}
           ) ++
           for(
             field <- @precedence_id_maps ++ @reserved_under_higher_precedence_id_maps,
             do: {field, :string_lists, &Map.get(&1, field, %{})}
           ) ++
           for(
             field <- @reserved_under_higher_precedence_id_lists,
             do: {field, {:or_empty, :strings}, &Map.get(&1, field, [])}
           )},
        {:put, "affected_contact_ids", &Report.affected_contact_ids/1},
        {:put, "affected_station_calendar_entry_ids",
         &Report.affected_station_calendar_entry_ids/1},
        {:put, "affected_station_reservation_ids", &Report.affected_station_reservation_ids/1},
        {:put, "station_reservation_expires_at_s", &Report.reservation_expires_at_s/1},
        {:put, "station_capacity_fractions", &Report.capacity_fractions/1},
        {:put, "provider_calendar_contention_group_ids", &ProviderContention.group_ids/1},
        {:put, "provider_calendar_contention_source_entry_ids",
         &ProviderContention.source_entry_ids/1},
        {:put, "provider_calendar_contention_provider_entry_ids",
         &ProviderContention.provider_entry_ids/1},
        {:put, "provider_calendar_contention_capacity_fractions",
         &ProviderContention.capacity_fractions/1},
        {:merge,
         fn fields ->
           %{
             "earliest_station_reservation_expires_at_s" =>
               min_list(fields["station_reservation_expires_at_s"]),
             "minimum_station_capacity_fraction" =>
               min_list(fields["station_capacity_fractions"]),
             "provider_calendar_contention_minimum_capacity_fraction" =>
               min_list(fields["provider_calendar_contention_capacity_fractions"])
           }
         end},
        {:routes, "direction_routing", @route_fields, []}
      ]
    }
  end

  defp grouped(specs) do
    for {identifier, grouping} <- specs do
      kind =
        if identifier == "station_capacity_fractions", do: :numeric_lists, else: :string_lists

      {"#{identifier}_by_#{grouping}", kind, &Report.grouped_values(&1, grouping, identifier)}
    end
  end

  @doc "The trust boundaries of the affected contacts and provider contention groups of a report."
  def row_trust_boundaries(%{} = report) do
    (Map.get(report, "affected_contacts", []) ++
       Map.get(report, "provider_calendar_contention_groups", []))
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.map(fn row ->
      row["trust_boundary"] || row["station_calendar_trust_boundary"] ||
        get_in(row, ["provenance", "trust_boundary"]) ||
        get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"])
    end)
  end

  defp min_list(values) when is_list(values), do: Enum.min(values, fn -> nil end)
  defp min_list(_values), do: nil
end
