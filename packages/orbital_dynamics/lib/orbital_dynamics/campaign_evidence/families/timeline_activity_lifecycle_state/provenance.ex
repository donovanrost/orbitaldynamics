defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityLifecycleState.Provenance do
  @moduledoc """
  The provenance stage of the timeline activity lifecycle state family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    review_required_count invalid_activity_input_count transition_application_provenance_count
  )
  @source_maps ~w(source_summary_model_counts source_summary_schema_contract_counts)
  @evidence_maps ~w(
    invalid_activity_input_reason_counts transition_decision_counts
    status_transition_decision_counts approval_transition_decision_counts
    planned_status_category_counts realized_status_category_counts
    planned_approval_category_counts realized_approval_category_counts
    status_transition_category_counts approval_transition_category_counts
  )
  @provenance_maps ~w(
    transition_application_provenance_helper_counts
    transition_application_provenance_category_counts
    transition_application_provenance_operator_action_reason_counts
    protection_decision_counts protection_category_counts
  )
  @maps @evidence_maps ++
          @provenance_maps ++
          ~w(required_operator_action_counts import_action_counts activity_id_counts
             timeline_id_counts review_activity_id_counts)

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_activity_lifecycle_state",
      name: "timeline_activity_lifecycle_state",
      replay: %{
        contract: nil,
        assumptions: [
          "timeline_mutation",
          "activity_lifecycle_application",
          "candidate_selection",
          :import_approval,
          "command_execution"
        ],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@source_maps, &{&1, :nonempty_map}) ++
             Enum.map(@maps, &{&1, :map}) ++
             [{"invalid_activity_input_reasons", :list}, {"action_routing", :strict_map}]}
        ],
        flags: [
          {:evidence,
           [
             {:positive_sum,
              [
                "source_report_row_count",
                "invalid_activity_input_count",
                "transition_application_provenance_count"
              ]},
             {:any_nonempty_map, @evidence_maps ++ @provenance_maps}
           ]},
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
          {"branch_local_timeline_activity_lifecycle_state_pressure",
           [{:flag, :evidence}, {:flag, :review}, {:flag, :routing}]},
          {"branch_local_activity_lifecycle_review_pressure", [{:flag, :review}]},
          {"branch_local_activity_lifecycle_action_pressure",
           [{:nonempty_map, "action_routing"}]},
          {"branch_local_activity_lifecycle_routing_pressure", [{:flag, :routing}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_activity_lifecycle_state_",
        identity: true,
        flags: [
          "branch_local_timeline_activity_lifecycle_state_pressure",
          {"branch_local_review_pressure", "branch_local_activity_lifecycle_review_pressure"},
          {"branch_local_action_pressure", "branch_local_activity_lifecycle_action_pressure"},
          {"branch_local_routing_pressure", "branch_local_activity_lifecycle_routing_pressure"}
        ],
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [{"action_routing", :field}] ++
            Enum.map(@source_maps ++ @maps, &{&1, :merge_count_maps})
      }
    }
  end
end
