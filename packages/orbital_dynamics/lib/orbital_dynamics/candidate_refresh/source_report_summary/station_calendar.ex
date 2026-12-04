defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.StationCalendar do
  @moduledoc false
  # Summarizes the `station_calendar_report.v1` inputs of a candidate refresh.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias __MODULE__.ProviderContention
  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_numeric_list_maps: 1,
      merge_string_list_maps: 1,
      normalize_trust_boundaries: 1,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  @fallback_contract "station_calendar_report.v1"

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

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract(reports),
      "count" => length(sources),
      "source_summary_model_counts" => count_report_field_values(reports, "source_summary_model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(reports, "source_summary_schema_contract"),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type")
    }

    trust_boundaries = trust_boundaries(reports)

    stations =
      %{
        "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
        "trust_boundaries" => trust_boundaries,
        "row_count" => sum_report_count(reports, &Report.row_count/1),
        "affected_contact_count" => sum_report_count(reports, &Report.affected_contact_count/1),
        "affected_contact_ids" => Report.affected_contact_ids(reports),
        "affected_station_calendar_entry_ids" =>
          Report.affected_station_calendar_entry_ids(reports),
        "affected_station_reservation_ids" => Report.affected_station_reservation_ids(reports),
        "reserved_by_counts" => merge_counts(reports, &Report.reserved_by_counts/1),
        "station_calendar_status_counts" => merge_counts(reports, &Report.status_counts/1),
        "affected_contact_ground_station_counts" =>
          merge_counts(reports, &Report.affected_contact_ground_station_counts/1),
        "affected_contact_availability_counts" =>
          merge_counts(reports, &Report.affected_contact_availability_counts/1)
      }
      |> Map.merge(grouped_fields(reports, @station_id_maps))

    expires_at_s = Report.reservation_expires_at_s(reports)
    capacity_fractions = Report.capacity_fractions(reports)

    capacities =
      %{
        "station_reservation_expires_at_s" => expires_at_s,
        "earliest_station_reservation_expires_at_s" => min_list(expires_at_s),
        "station_capacity_fractions" => capacity_fractions,
        "minimum_station_capacity_fraction" => min_list(capacity_fractions)
      }
      |> Map.merge(grouped_fields(reports, @station_capacity_maps))

    directions =
      %{"direction_counts" => merge_counts(reports, &Report.direction_counts/1)}
      |> Map.merge(grouped_fields(reports, @station_direction_maps))
      |> Map.merge(%{
        "provider_calendar_contention_direction_counts" =>
          merge_counts(reports, &ProviderContention.direction_counts/1),
        "provider_calendar_contention_capacity_fractions_by_direction" =>
          merge_numbers(reports, &ProviderContention.capacity_fractions_by_direction/1),
        "provider_calendar_contention_provider_ids_by_direction" =>
          merge_ids(reports, &ProviderContention.provider_ids_by_direction/1),
        "provider_calendar_contention_group_ids_by_direction" =>
          merge_ids(reports, &ProviderContention.group_ids_by_direction/1),
        "provider_calendar_contention_source_entry_ids_by_direction" =>
          merge_ids(reports, &ProviderContention.source_entry_ids_by_direction/1),
        "provider_calendar_contention_provider_entry_ids_by_direction" =>
          merge_ids(reports, &ProviderContention.provider_entry_ids_by_direction/1)
      })

    directions = Map.put(directions, "direction_routing", direction_routing(directions))

    contention_capacity_fractions = ProviderContention.capacity_fractions(reports)

    contention = %{
      "provider_calendar_contention_group_count" =>
        sum_report_count(reports, &Report.provider_calendar_contention_group_count/1),
      "provider_calendar_contention_provider_counts" =>
        merge_counts(reports, &ProviderContention.provider_counts/1),
      "provider_calendar_contention_ground_station_counts" =>
        merge_counts(reports, &ProviderContention.ground_station_counts/1),
      "provider_calendar_contention_group_ids" => ProviderContention.group_ids(reports),
      "provider_calendar_contention_source_entry_ids" =>
        ProviderContention.source_entry_ids(reports),
      "provider_calendar_contention_provider_entry_ids" =>
        ProviderContention.provider_entry_ids(reports),
      "provider_calendar_contention_provider_entry_ids_by_provider" =>
        merge_ids(reports, &ProviderContention.provider_entry_ids_by_provider/1),
      "provider_calendar_contention_provider_entry_ids_by_ground_station" =>
        merge_ids(reports, &ProviderContention.provider_entry_ids_by_ground_station/1),
      "provider_calendar_contention_capacity_fractions" => contention_capacity_fractions,
      "provider_calendar_contention_minimum_capacity_fraction" =>
        min_list(contention_capacity_fractions),
      "provider_calendar_contention_capacity_fractions_by_provider" =>
        merge_numbers(reports, &ProviderContention.capacity_fractions_by_provider/1),
      "provider_calendar_contention_capacity_fractions_by_ground_station" =>
        merge_numbers(reports, &ProviderContention.capacity_fractions_by_ground_station/1)
    }

    precedence =
      %{
        "precedence_review_status_counts" =>
          count_report_field_values(reports, "precedence_review_status")
      }
      |> Map.merge(report_maps(reports, @precedence_count_maps, &merge_count_maps/1))
      |> Map.merge(report_maps(reports, @precedence_id_maps, &merge_string_list_maps/1))
      |> Map.put(
        "reserved_under_higher_precedence_contact_count",
        sum_report_count(reports, &Report.reserved_under_higher_precedence_contact_count/1)
      )
      |> Map.merge(
        Map.new(@reserved_under_higher_precedence_id_lists, fn field ->
          {field, reports |> Enum.flat_map(&Map.get(&1, field, [])) |> sorted_string_values()}
        end)
      )
      |> Map.merge(
        report_maps(reports, @reserved_under_higher_precedence_id_maps, &merge_string_list_maps/1)
      )

    source
    |> Map.merge(stations)
    |> Map.merge(capacities)
    |> Map.merge(directions)
    |> Map.merge(contention)
    |> Map.merge(precedence)
    |> compact_map()
  end

  defp contract(reports) do
    reports
    |> Enum.map(
      &(Map.get(&1, "source_summary_schema_contract") || Map.get(&1, "schema_contract"))
    )
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> @fallback_contract
    end
  end

  defp trust_boundaries(reports) do
    reports
    |> Enum.flat_map(&report_trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  defp report_trust_boundaries(%{} = report) do
    (Map.get(report, "affected_contacts", []) ++
       Map.get(report, "provider_calendar_contention_groups", []))
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.map(fn row ->
      row["trust_boundary"] || row["station_calendar_trust_boundary"] ||
        get_in(row, ["provenance", "trust_boundary"]) ||
        get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"])
    end)
    |> Kernel.++(source_report_trust_boundaries([report]))
  end

  defp grouped_fields(reports, specs) do
    for {identifier, grouping} <- specs, into: %{} do
      merge =
        if identifier == "station_capacity_fractions",
          do: &merge_numeric_list_maps/1,
          else: &merge_string_list_maps/1

      {"#{identifier}_by_#{grouping}",
       reports |> Enum.map(&Report.grouped_values(&1, grouping, identifier)) |> merge.()}
    end
  end

  defp direction_routing(fields) do
    maps =
      Map.new(@route_fields, fn {_route_field, field, _default} ->
        {field, map_or_empty(fields[field])}
      end)

    maps
    |> Map.values()
    |> Enum.flat_map(&Map.keys/1)
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn direction ->
      route =
        Map.new(@route_fields, fn {route_field, field, default} ->
          {route_field, Map.get(maps[field], direction, default)}
        end)

      {direction, compact_map(route)}
    end)
    |> non_empty_map()
  end

  # The maps each report declares under `fields`, merged across reports.
  defp report_maps(reports, fields, merge) do
    Map.new(fields, fn field ->
      {field, reports |> Enum.map(&Map.get(&1, field, %{})) |> merge.()}
    end)
  end

  defp merge_counts(reports, value_fun), do: reports |> Enum.map(value_fun) |> merge_count_maps()

  defp merge_ids(reports, value_fun),
    do: reports |> Enum.map(value_fun) |> merge_string_list_maps()

  defp merge_numbers(reports, value_fun),
    do: reports |> Enum.map(value_fun) |> merge_numeric_list_maps()

  defp min_list(values) when is_list(values), do: Enum.min(values, fn -> nil end)
  defp min_list(_values), do: nil

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
