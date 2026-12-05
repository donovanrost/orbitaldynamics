defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Provenance do
  @moduledoc """
  The provenance stage of the resource projection family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    projected_resource_count invalid_activity_input_count invalid_resource_summary_input_count
  )
  @source_counts ~w(source_artifact_type_counts source_flow_summary_model_counts)
  @activity_maps ~w(
    resource_pressure_activity_id_counts resource_pressure_activity_ids_by_status
    resource_pressure_activity_ids_by_type resource_pressure_activity_ids_by_ground_station
    resource_pressure_activity_ids_by_spacecraft
  )
  @maps ~w(
    resource_pressure_status_counts ground_station_counts resource_projection_spacecraft_counts
    resource_pressure_type_counts resource_pressure_direction_counts
    resource_pressure_activity_ids_by_direction resource_pressure_direction_routing
  ) ++ @activity_maps
  @evidence_maps ~w(
    resource_pressure_ground_station_ids_by_type resource_pressure_source_window_ids_by_status
    resource_pressure_source_window_ids_by_type
    resource_pressure_station_calendar_entry_ids_by_status
    resource_pressure_station_calendar_entry_ids_by_type
    resource_pressure_station_calendar_provider_ids_by_status
    resource_pressure_station_calendar_provider_ids_by_type
    resource_pressure_station_calendar_provider_entry_ids_by_status
    resource_pressure_station_calendar_provider_entry_ids_by_type
  )
  @invalid_ids ~w(invalid_activity_input_ids invalid_resource_summary_input_ids)
  @routing_maps ~w(
    resource_pressure_status_counts resource_pressure_type_counts ground_station_counts
    resource_projection_spacecraft_counts resource_pressure_direction_counts
    resource_pressure_activity_ids_by_direction resource_pressure_direction_routing
  ) ++ @activity_maps ++ @evidence_maps

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "resource_projection_report",
      name: "resource_projection",
      replay: %{
        contract: "resource_projection_report.v1",
        assumptions: ["resource_projection", "candidate_selection", :import_approval],
        steps: [
          {:copy,
           Enum.map(@source_counts, &{&1, :nonempty_map}) ++
             Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@maps, &{&1, :map}) ++
             Enum.map(@evidence_maps ++ @invalid_ids, &{&1, :value}) ++
             [{"resource_pressure_directions", :list}]}
        ],
        flags: [
          {:routing,
           [{:any_nonempty_map, @routing_maps}, {:nonempty_list, "resource_pressure_directions"}]},
          {:invalid,
           [
             {:positive_sum,
              ["invalid_activity_input_count", "invalid_resource_summary_input_count"]},
             {:any_nonempty_list, @invalid_ids}
           ]},
          {:projected, [{:positive, "projected_resource_count"}]},
          {"branch_local_resource_projection_pressure",
           [{:flag, :projected}, {:flag, :invalid}, {:flag, :routing}]},
          {"branch_local_projected_resource_pressure", [{:flag, :projected}, {:flag, :routing}]},
          {"branch_local_invalid_resource_projection_pressure", [{:flag, :invalid}]},
          {"branch_local_activity_pressure",
           [{:any_nonempty_map, ["resource_pressure_activity_ids_by_direction" | @activity_maps]}]}
        ]
      },
      projection: %{
        prefix: "source_report_resource_projection_",
        identity: true,
        flags: ~w(
          branch_local_resource_projection_pressure branch_local_projected_resource_pressure
          branch_local_invalid_resource_projection_pressure branch_local_activity_pressure
        ),
        fields:
          [{"projected_resource_count", :count}] ++
            Enum.map(@source_counts, &{&1, :merge_count_maps}) ++
            [
              {"invalid_activity_input_count", :count},
              {"invalid_resource_summary_input_count", :count},
              {"invalid_activity_input_ids", :merge_string_lists},
              {"invalid_resource_summary_input_ids", :merge_string_lists},
              {"resource_pressure_status_counts", :merge_count_maps},
              {"ground_station_counts", :merge_count_maps},
              {"spacecraft_counts", :merge_count_maps, "resource_projection_spacecraft_counts"},
              {"resource_pressure_type_counts", :merge_count_maps},
              {"resource_pressure_activity_id_counts", :merge_count_maps}
            ] ++
            Enum.map(
              ~w(resource_pressure_activity_ids_by_status resource_pressure_activity_ids_by_type
                 resource_pressure_activity_ids_by_ground_station
                 resource_pressure_activity_ids_by_spacecraft),
              &{&1, :merge_string_list_maps}
            ) ++
            [
              {"resource_pressure_direction_counts", :merge_count_maps},
              {"resource_pressure_directions", :field},
              {"resource_pressure_activity_ids_by_direction", :merge_string_list_maps},
              {"resource_pressure_direction_routing", :field}
            ] ++ Enum.map(@evidence_maps, &{&1, :merge_string_list_maps})
      }
    }
  end
end
