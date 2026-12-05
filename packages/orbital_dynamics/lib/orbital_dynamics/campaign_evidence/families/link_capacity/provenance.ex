defmodule OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Provenance do
  @moduledoc """
  The provenance stage of the link capacity family: the replay summary of the family's source
  report summary and the prefixed fields it contributes to the source report summary.
  """

  alias Orbital.Lineage.Aggregate

  @identifiers ~w(contact_ids source_window_ids station_calendar_entry_ids station_calendar_provider_entry_ids)

  @row_counts ~w(selected_shortfall_row_count actual_shortfall_row_count actual_throughput_row_count capacity_adjusted_throughput_row_count)
  @throughput ~w(capacity_adjusted_throughput_mb selected_capacity_adjusted_throughput_mb unused_capacity_adjusted_throughput_mb)
  @throughput_totals Enum.map(@throughput, &"#{&1}_total")

  @capacity_adjusted_maps for grouping <- ~w(ground_station direction),
                              field <- @throughput,
                              do: "#{field}_by_#{grouping}"

  @requirement_status_id_maps Enum.map(@identifiers, &"#{&1}_by_requirement_status")
  @requirement_status_maps ["downlink_requirement_status_counts" | @requirement_status_id_maps]
  @actual_lists Enum.map(@identifiers, &"actual_throughput_#{&1}")
  @selected_lists Enum.map(@identifiers, &"selected_#{&1}")

  # Routing fields in pressure order; "directions" and the selected lists are lists.
  @routing_fields ~w(ground_station_counts direction_counts directions spacecraft_counts) ++
                    Enum.map(@identifiers, &"#{&1}_by_direction") ++
                    ["direction_routing"] ++
                    for(
                      grouping <- ~w(ground_station spacecraft),
                      ids <- @identifiers,
                      do: "#{ids}_by_#{grouping}"
                    ) ++ ["selected_contact_id_counts" | @selected_lists]

  @list_fields ["directions" | @selected_lists] ++ @actual_lists
  @map_fields (@routing_fields -- @list_fields) ++
                @capacity_adjusted_maps ++
                ["actual_throughput_contact_id_counts" | @requirement_status_maps]

  @relay_counts ~w(relay_route_count direct_downlink_route_count)
  @relay_lists ~w(relay_route_ids source_spacecraft_ids relay_spacecraft_ids ground_downlink_contact_ids)
  @relay_maps ~w(
    relay_custody_status_counts relay_latency_status_counts relay_risk_status_counts
    relay_route_ids_by_custody_status relay_route_ids_by_latency_status
    relay_route_ids_by_risk_status relay_route_ids_by_ground_station
  )

  @pressure_flags ~w(
    branch_local_link_capacity_pressure branch_local_capacity_adjusted_throughput_pressure
    branch_local_downlink_shortfall_pressure branch_local_actual_throughput_pressure
  )

  @doc "The provenance declaration (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`)."
  def declaration do
    %{
      key: "link_capacity_report",
      name: "link_capacity",
      replay: %{
        assumptions: ["contact_allocation", "candidate_selection", :import_approval],
        contract: "link_capacity_report.v1",
        steps: [{:copy, copy_specs()}],
        flags: flags()
      },
      projection: %{
        prefix: "source_report_link_capacity_",
        flags: @pressure_flags,
        fields: projection_fields()
      }
    }
  end

  defp copy_specs do
    Enum.map(@row_counts, &{&1, :integer}) ++
      Enum.map(@throughput_totals, &{&1, :fraction}) ++
      Enum.map(@map_fields, &{&1, :map}) ++
      Enum.map(@list_fields, &{&1, :list}) ++
      Enum.map(@relay_counts, &{&1, :count}) ++
      Enum.map(@relay_lists ++ @relay_maps, &{&1, :value})
  end

  # Each check of a flag is one condition; the first that holds makes the flag true.
  defp flags do
    [
      {:capacity_adjusted,
       [{:positive, "capacity_adjusted_throughput_row_count"}] ++
         Enum.map(@throughput_totals, &{:positive, &1}) ++
         [{:any_nonempty_map, @capacity_adjusted_maps}]},
      {:shortfall,
       [
         {:positive_sum, ["selected_shortfall_row_count", "actual_shortfall_row_count"]},
         {:any_nonempty_map, @requirement_status_maps}
       ]},
      {:actual,
       [
         {:positive, "actual_throughput_row_count"},
         {:nonempty_map, "actual_throughput_contact_id_counts"}
       ] ++
         Enum.map(@actual_lists, &{:nonempty_list, &1}) ++
         [{:fun, &actual_requirement_status?/1}]},
      {:throughput,
       [
         {:positive_sum, @row_counts},
         {:any_nonempty_map, @requirement_status_maps},
         {:nonempty_map, "actual_throughput_contact_id_counts"}
       ] ++ Enum.map(@actual_lists, &{:nonempty_list, &1}) ++ [{:flag, :capacity_adjusted}]},
      {:routing,
       Enum.map(@routing_fields, fn field ->
         if field in ["directions" | @selected_lists],
           do: {:nonempty_list, field},
           else: {:nonempty_map, field}
       end)},
      {:relay,
       Enum.map(@relay_counts, &{:positive, &1}) ++
         Enum.map(@relay_lists, &{:nonempty_list, &1}) ++
         [{:any_nonempty_map, @relay_maps}]},
      {"branch_local_link_capacity_pressure",
       [{:flag, :throughput}, {:flag, :routing}, {:flag, :relay}, {:flag, :capacity_adjusted}]},
      {"branch_local_capacity_adjusted_throughput_pressure", [{:flag, :capacity_adjusted}]},
      {"branch_local_downlink_shortfall_pressure", [{:flag, :shortfall}]},
      {"branch_local_actual_throughput_pressure", [{:flag, :actual}]}
    ]
  end

  defp actual_requirement_status?(fields) do
    Enum.any?(@requirement_status_id_maps, fn field ->
      case fields[field] do
        %{} = ids_by_status ->
          ids_by_status
          |> Map.keys()
          |> Enum.map(&Aggregate.token/1)
          |> Enum.any?(&String.starts_with?(&1 || "", "actual_"))

        _value ->
          false
      end
    end)
  end

  # {suffix, operation, source field}, in the order the fields have always been computed.
  defp projection_fields do
    List.flatten([
      {"contract", :field},
      {"count", :identity_count},
      {"row_count", :identity_count},
      {"paths", :identity_field},
      for(field <- @row_counts, do: {field, :count}),
      for(field <- @throughput, do: {"#{field}_total", :numeric_sum}),
      for(
        grouping <- ~w(ground_station direction),
        field <- @throughput,
        do: {"#{field}_by_#{grouping}", :merge_numeric_maps}
      ),
      for(
        field <- ~w(ground_station_counts spacecraft_counts direction_counts),
        do: {field, :merge_count_maps, field}
      ),
      {"directions", :field},
      for(
        ids <- @identifiers,
        do: {"#{ids}_by_direction", :merge_string_list_maps}
      ),
      {"direction_routing", :field},
      for(
        grouping <- ~w(ground_station spacecraft),
        ids <- @identifiers,
        do: {"#{ids}_by_#{grouping}", :merge_string_list_maps}
      ),
      for(
        kind <- ~w(selected actual_throughput),
        do: [
          {"#{kind}_contact_id_counts", :merge_count_maps}
          | for(ids <- @identifiers, do: {"#{kind}_#{ids}", :merge_string_lists})
        ]
      ),
      {"downlink_requirement_status_counts", :merge_count_maps},
      for(
        ids <- @identifiers,
        do: {"#{ids}_by_requirement_status", :merge_string_list_maps}
      )
    ])
  end
end
