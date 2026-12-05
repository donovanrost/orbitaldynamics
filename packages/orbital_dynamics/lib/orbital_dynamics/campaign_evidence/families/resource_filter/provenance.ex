defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Provenance do
  @moduledoc """
  The provenance stage of the resource filter family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @blocking_maps ~w(
    resource_filter_spacecraft_counts resource_filter_resource_counts
    resource_filter_blocking_dimension_counts candidate_ids_by_spacecraft
    candidate_ids_by_resource candidate_ids_by_blocking_dimension
  )
  @direction_maps ~w(direction_counts candidate_ids_by_direction direction_routing)
  @suppression_maps ~w(
    suppressed_reason_counts candidate_ids_by_spacecraft candidate_ids_by_resource
    candidate_ids_by_blocking_dimension candidate_ids_by_suppressed_reason
  ) ++ @direction_maps
  @maps ~w(suppressed_reason_counts candidate_ids_by_suppressed_reason) ++
          @blocking_maps ++ @direction_maps

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "resource_filter_report",
      name: "resource_filter",
      replay: %{
        contract: "resource_filter_report.v1",
        assumptions: ["resource_filter", "candidate_selection", :import_approval],
        steps: [
          {:copy,
           [
             {"suppressed_candidate_count", :integer},
             {"invalid_resource_summary_input_count", :integer},
             {"invalid_resource_summary_input_ids", :value},
             {"directions", :list}
           ] ++ Enum.map(@maps, &{&1, :map})}
        ],
        flags: [
          {:invalid_ids, [{:nonempty_list, "invalid_resource_summary_input_ids"}]},
          {"branch_local_resource_filter_pressure",
           [
             {:positive_sum,
              ["suppressed_candidate_count", "invalid_resource_summary_input_count"]},
             {:any_nonempty_map, @maps},
             {:nonempty_list, "directions"},
             {:flag, :invalid_ids}
           ]},
          {"branch_local_candidate_suppression_pressure",
           [
             {:positive, "suppressed_candidate_count"},
             {:any_nonempty_map, @suppression_maps},
             {:nonempty_list, "directions"}
           ]},
          {"branch_local_invalid_resource_summary_pressure",
           [{:positive, "invalid_resource_summary_input_count"}, {:flag, :invalid_ids}]},
          {"branch_local_resource_blocking_pressure", [{:any_nonempty_map, @blocking_maps}]}
        ]
      },
      projection: %{
        prefix: "source_report_resource_filter_",
        identity: true,
        flags: ~w(
          branch_local_resource_filter_pressure branch_local_candidate_suppression_pressure
          branch_local_invalid_resource_summary_pressure branch_local_resource_blocking_pressure
        ),
        fields: [
          {"suppressed_candidate_count", :count},
          {"invalid_resource_summary_input_count", :count},
          {"invalid_resource_summary_input_ids", :merge_string_lists},
          {"suppressed_reason_counts", :merge_count_maps},
          {"candidate_ids_by_suppressed_reason", :merge_string_list_maps},
          {"spacecraft_counts", :merge_count_maps, "resource_filter_spacecraft_counts"},
          {"candidate_ids_by_spacecraft", :merge_string_list_maps},
          {"resource_counts", :merge_count_maps, "resource_filter_resource_counts"},
          {"candidate_ids_by_resource", :merge_string_list_maps},
          {"blocking_dimension_counts", :merge_count_maps,
           "resource_filter_blocking_dimension_counts"},
          {"candidate_ids_by_blocking_dimension", :merge_string_list_maps},
          {"direction_counts", :merge_count_maps},
          {"directions", :field},
          {"candidate_ids_by_direction", :merge_string_list_maps},
          {"direction_routing", :field}
        ]
      }
    }
  end
end
