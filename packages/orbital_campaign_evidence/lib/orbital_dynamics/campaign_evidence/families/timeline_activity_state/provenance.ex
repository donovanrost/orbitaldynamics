defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityState.Provenance do
  @moduledoc """
  The provenance stage of the timeline activity state family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @source_maps ~w(source_summary_model_counts source_summary_schema_contract_counts)
  @maps ~w(
    state_status_counts transition_decision_counts required_operator_action_counts
    import_action_counts activity_id_counts timeline_id_counts review_activity_id_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_activity_state",
      name: "timeline_activity_state",
      replay: %{
        contract: nil,
        assumptions: [
          "timeline_mutation",
          "activity_state_application",
          "candidate_selection",
          :import_approval,
          "command_execution"
        ],
        steps: [
          {:copy,
           [{"review_required_count", :integer}, {"action_routing", :strict_map}] ++
             Enum.map(@source_maps, &{&1, :nonempty_map}) ++ Enum.map(@maps, &{&1, :map})}
        ],
        flags: [
          {:review,
           [
             {:positive, "review_required_count"},
             {:map_key_prefix, "required_operator_action_counts", "review"},
             {:nonempty_map, "review_activity_id_counts"}
           ]},
          {:routing,
           [
             {:any_nonempty_map,
              ~w(activity_id_counts timeline_id_counts review_activity_id_counts action_routing)}
           ]},
          {"branch_local_timeline_activity_state_pressure",
           [
             {:positive, "source_report_row_count"},
             {:any_nonempty_map,
              ~w(state_status_counts transition_decision_counts import_action_counts)},
             {:flag, :review},
             {:flag, :routing}
           ]},
          {"branch_local_activity_state_review_pressure", [{:flag, :review}]},
          {"branch_local_activity_state_action_pressure", [{:nonempty_map, "action_routing"}]},
          {"branch_local_activity_state_routing_pressure", [{:flag, :routing}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_activity_state_",
        identity: true,
        flags: [
          "branch_local_timeline_activity_state_pressure",
          {"branch_local_review_pressure", "branch_local_activity_state_review_pressure"},
          {"branch_local_action_pressure", "branch_local_activity_state_action_pressure"},
          {"branch_local_routing_pressure", "branch_local_activity_state_routing_pressure"}
        ],
        fields:
          [{"review_required_count", :count}, {"invalid_activity_input_count", :count}] ++
            Enum.map(
              @source_maps ++ ["invalid_activity_input_reason_counts" | @maps],
              &{&1, :merge_count_maps}
            ) ++ [{"action_routing", :field}]
      }
    }
  end
end
