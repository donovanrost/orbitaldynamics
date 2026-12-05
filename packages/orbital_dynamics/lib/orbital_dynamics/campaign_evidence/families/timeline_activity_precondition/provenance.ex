defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.Provenance do
  @moduledoc """
  The provenance stage of the timeline activity precondition family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(blocked_precondition_count review_precondition_count invalid_activity_input_count)
  @source_maps ~w(source_summary_model_counts source_summary_schema_contract_counts)
  @dependency_maps ~w(
    dependency_activity_id_counts dependency_timeline_id_counts
    duplicate_dependency_activity_id_counts duplicate_dependency_timeline_id_counts
  )
  @exclusivity_maps ~w(
    exclusive_with_activity_id_counts exclusive_with_timeline_id_counts
    duplicate_exclusivity_activity_id_counts duplicate_exclusivity_timeline_id_counts
    allow_overlap_counts
  )
  @routing_maps ~w(activity_id_counts timeline_id_counts)
  @maps @dependency_maps ++
          @exclusivity_maps ++
          @routing_maps ++
          ~w(precondition_status_counts blocked_precondition_type_counts
             review_precondition_type_counts invalid_activity_input_reason_counts)

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_activity_precondition_summary",
      name: "timeline_activity_precondition",
      plain_name: "timeline_activity_precondition_summary",
      replay: %{
        contract: "timeline_activity_precondition_summary.v1",
        assumptions: [
          "timeline_mutation",
          "activity_precondition_evaluation",
          {"resource_authority", "not_reserved_by_summary"},
          "candidate_selection",
          :import_approval,
          "command_execution"
        ],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@source_maps, &{&1, :nonempty_map}) ++
             Enum.map(@maps, &{&1, :map}) ++ [{"invalid_activity_input_reasons", :list}]}
        ],
        flags: [
          {:dependency, [{:any_nonempty_map, @dependency_maps}]},
          {:exclusivity, [{:any_nonempty_map, @exclusivity_maps}]},
          {:routing, [{:any_nonempty_map, @routing_maps}]},
          {:review,
           [
             {:positive, "review_precondition_count"},
             {:positive_at, "precondition_status_counts", "review_required"},
             {:nonempty_map, "review_precondition_type_counts"}
           ]},
          {:invalid_input,
           [
             {:positive, "invalid_activity_input_count"},
             {:nonempty_map, "invalid_activity_input_reason_counts"}
           ]},
          {"branch_local_timeline_activity_precondition_pressure",
           [
             {:positive, "source_report_row_count"},
             {:positive_sum, ["blocked_precondition_count", "review_precondition_count"]},
             {:any_nonempty_map,
              ["precondition_status_counts", "blocked_precondition_type_counts"]},
             {:flag, :review},
             {:flag, :dependency},
             {:flag, :exclusivity},
             {:flag, :invalid_input},
             {:flag, :routing}
           ]},
          {"branch_local_activity_precondition_review_pressure", [{:flag, :review}]},
          {"branch_local_activity_precondition_dependency_pressure", [{:flag, :dependency}]},
          {"branch_local_activity_precondition_exclusivity_pressure", [{:flag, :exclusivity}]},
          {"branch_local_activity_precondition_invalid_input_pressure",
           [{:flag, :invalid_input}]},
          {"branch_local_activity_precondition_routing_pressure", [{:flag, :routing}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_activity_precondition_",
        identity: true,
        flags: [
          "branch_local_timeline_activity_precondition_pressure",
          {"branch_local_review_pressure", "branch_local_activity_precondition_review_pressure"},
          {"branch_local_dependency_pressure",
           "branch_local_activity_precondition_dependency_pressure"},
          {"branch_local_exclusivity_pressure",
           "branch_local_activity_precondition_exclusivity_pressure"},
          {"branch_local_invalid_input_pressure",
           "branch_local_activity_precondition_invalid_input_pressure"},
          {"branch_local_routing_pressure", "branch_local_activity_precondition_routing_pressure"}
        ],
        fields:
          [{"status_counts", :merge_count_maps, "precondition_status_counts"}] ++
            Enum.map(@counts, &{&1, :count}) ++
            Enum.map(
              @source_maps ++
                ~w(blocked_precondition_type_counts review_precondition_type_counts
                   invalid_activity_input_reason_counts activity_id_counts timeline_id_counts
                   dependency_activity_id_counts dependency_timeline_id_counts
                   exclusive_with_activity_id_counts exclusive_with_timeline_id_counts
                   duplicate_dependency_activity_id_counts duplicate_dependency_timeline_id_counts
                   duplicate_exclusivity_activity_id_counts duplicate_exclusivity_timeline_id_counts
                   allow_overlap_counts),
              &{&1, :merge_count_maps}
            ) ++ [{"invalid_activity_input_reasons", :merge_nonblank_string_lists}]
      }
    }
  end
end
