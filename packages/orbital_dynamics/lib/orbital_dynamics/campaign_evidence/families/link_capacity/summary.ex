defmodule OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Summary do
  @moduledoc """
  The summary stage of the link capacity family: the declaration `Orbital.Lineage.Summary`
  builds the summary of the `link_capacity_report.v2` reports and the
  `link_capacity_summary.v2` / `relay_data_path_summary.v1` summaries of a candidate refresh from.

  The readers of one report's values are in `__MODULE__.Report`; what is merged and how is
  declared here.
  """

  alias __MODULE__.Report
  alias Orbital.Lineage.Summary

  @row_counts ~w(
    row_count selected_shortfall_row_count actual_shortfall_row_count
    actual_throughput_row_count capacity_adjusted_throughput_row_count
  )

  @throughput_fields ~w(
    capacity_adjusted_throughput_mb selected_capacity_adjusted_throughput_mb
    unused_capacity_adjusted_throughput_mb
  )

  @relay_ids ~w(relay_route_ids source_spacecraft_ids relay_spacecraft_ids ground_downlink_contact_ids)
  @relay_statuses ~w(custody_status latency_status risk_status)

  @trust %{
    row: [
      "trust_boundary",
      ["provenance", "trust_boundary"],
      ["source_link_capacity", "trust_boundary"],
      ["source_link_capacity", "provenance", "trust_boundary"],
      "_source_report_trust_boundary"
    ],
    report: [["trust_boundary"], ["provenance", "trust_boundary"]]
  }

  @doc "The summary declaration (see `Orbital.Lineage.Summary`)."
  def declaration do
    identifiers = Report.identifiers()

    %{
      prepare: &Report.normalize/1,
      header: %{contract: {:derived, "link_capacity_report.v2"}, trust: @trust},
      steps: [
        {:fields,
         [
           for(
             grouping <- ~w(ground_station spacecraft requirement_status),
             identifier <- identifiers,
             do:
               {"#{identifier}_by_#{grouping}", :string_lists,
                &Report.grouped_ids(&1, grouping, identifier)}
           ),
           {"downlink_requirement_status_counts", :count_maps,
            &Report.requirement_status_counts/1},
           for(field <- @row_counts, do: {field, :sum_count, &Report.row_count(&1, field)}),
           {"ground_station_counts", :count_maps, &Report.ground_station_counts/1},
           {"spacecraft_counts", :count_maps, &Report.spacecraft_counts/1},
           for(
             field <- @throughput_fields,
             do: {"#{field}_total", :sum_number, &Report.numeric_total(&1, field)}
           ),
           for(
             field <- @throughput_fields,
             do:
               {"#{field}_by_ground_station", :numeric_maps,
                &Report.numeric_values_by_ground_station(&1, field)}
           ),
           for(
             kind <- ~w(selected actual_throughput),
             value <- identifiers ++ ["contact_id_counts"],
             do: lineage_field(kind, value)
           ),
           {"direction_counts", :count_maps, &Report.direction_counts/1},
           for(
             identifier <- identifiers,
             do:
               {"#{identifier}_by_direction", :string_lists,
                &Report.grouped_ids(&1, "direction", identifier)}
           ),
           for(
             field <- @throughput_fields,
             do:
               {"#{field}_by_direction", :numeric_maps,
                &Report.numeric_values_by_direction(&1, field)}
           ),
           for(
             field <- ~w(relay_route_count direct_downlink_route_count),
             do: {field, :sum_count_or_nil, &Report.route_count(&1, field)}
           ),
           for(field <- @relay_ids, do: {field, :strings, &Report.relay_ids(&1, field)}),
           {"relay_route_ids_by_ground_station", :string_lists,
            &Report.relay_route_ids_by(&1, "ground_station_id")},
           for(
             status <- @relay_statuses,
             do: {"relay_#{status}_counts", :count_maps, &Report.relay_status_counts(&1, status)}
           ),
           for(
             status <- @relay_statuses,
             do:
               {"relay_route_ids_by_#{status}", :string_lists,
                &Report.relay_route_ids_by(&1, status)}
           )
         ]
         |> List.flatten()},
        {:merge, &direction_fields(&1, identifiers)}
      ]
    }
  end

  @doc "The sorted trust boundaries a link capacity report (or a list of reports) declares."
  def source_link_capacity_report_trust_boundaries(reports) when is_list(reports),
    do: Summary.trust_boundaries(Enum.filter(reports, &is_map/1), @trust)

  def source_link_capacity_report_trust_boundaries(%{} = report),
    do: Summary.trust_boundaries([report], @trust)

  def source_link_capacity_report_trust_boundaries(_report), do: []

  defp lineage_field(kind, "contact_id_counts"),
    do: {"#{kind}_contact_id_counts", :count_maps, &Report.lineage_contact_id_counts(&1, kind)}

  defp lineage_field(kind, identifier),
    do: {"#{kind}_#{identifier}", :strings, &Report.lineage_ids(&1, kind, identifier)}

  # The directions any directional map names, and the per-direction routes.
  defp direction_fields(fields, identifiers) do
    route_maps =
      [{"contact_count", fields["direction_counts"]}] ++
        Enum.map(identifiers, &{&1, fields["#{&1}_by_direction"]}) ++
        Enum.map(@throughput_fields, &{&1, fields["#{&1}_by_direction"]})

    %{
      "directions" => route_maps |> direction_names() |> non_empty_list(),
      "direction_routing" => direction_routing(route_maps, identifiers)
    }
  end

  # One route per direction named by any of the maps; ids default to [].
  defp direction_routing(route_maps, identifiers) do
    route_maps = Enum.map(route_maps, fn {field, values} -> {field, map_or_empty(values)} end)

    route_maps
    |> direction_names()
    |> Map.new(fn direction ->
      route =
        Map.new(route_maps, fn {field, values} ->
          {field, Map.get(values, direction, if(field in identifiers, do: [], else: nil))}
        end)

      {direction, Orbital.Artifact.Encoding.compact_map(route)}
    end)
    |> case do
      map when map_size(map) == 0 -> nil
      map -> map
    end
  end

  defp direction_names(route_maps) do
    route_maps
    |> Enum.flat_map(fn {_field, values} -> values |> map_or_empty() |> Map.keys() end)
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_value), do: %{}

  defp non_empty_list([]), do: nil
  defp non_empty_list(values), do: values
end
