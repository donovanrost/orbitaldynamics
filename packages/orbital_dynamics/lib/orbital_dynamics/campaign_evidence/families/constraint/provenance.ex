defmodule OrbitalDynamics.CampaignEvidence.Families.Constraint.Provenance do
  @moduledoc """
  The provenance stage of the constraint family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(downlink_gap_row_count resource_margin_row_count)
  @resource_maps ~w(constraint_resource_counts constraint_spacecraft_counts)
  @routing_maps ~w(
    ground_station_counts constraint_metric_counts constraint_id_counts source_activity_id_counts
  ) ++ @resource_maps

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "constraint_report",
      name: "constraint",
      replay: %{
        contract: "constraint_report.v1",
        contract_mode: :any,
        assumptions: [
          "objective_generation",
          "resource_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(["status_counts" | @routing_maps], &{&1, :map})}
        ],
        flags: [
          {:downlink_gap, [{:positive, "downlink_gap_row_count"}]},
          {:resource_margin,
           [{:positive, "resource_margin_row_count"}, {:any_nonempty_map, @resource_maps}]},
          {:routing, [{:any_nonempty_map, @routing_maps}]},
          {"branch_local_constraint_pressure",
           [
             {:flag, :downlink_gap},
             {:nonempty_map, "status_counts"},
             {:flag, :resource_margin},
             {:flag, :routing}
           ]},
          {"branch_local_downlink_gap_pressure", [{:flag, :downlink_gap}]},
          {"branch_local_resource_margin_pressure", [{:flag, :resource_margin}]},
          {"branch_local_constraint_routing_pressure", [{:flag, :routing}]}
        ]
      },
      projection: %{
        prefix: "source_report_constraint_",
        identity: true,
        flags: ~w(
          branch_local_constraint_pressure branch_local_downlink_gap_pressure
          branch_local_resource_margin_pressure branch_local_constraint_routing_pressure
        ),
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [
              {"status_counts", :merge_count_maps},
              {"ground_station_counts", :merge_count_maps},
              {"metric_counts", :merge_count_maps, "constraint_metric_counts"},
              {"id_counts", :merge_count_maps, "constraint_id_counts"},
              {"source_activity_id_counts", :merge_count_maps},
              {"resource_counts", :merge_count_maps, "constraint_resource_counts"},
              {"spacecraft_counts", :merge_count_maps, "constraint_spacecraft_counts"}
            ]
      }
    }
  end
end
