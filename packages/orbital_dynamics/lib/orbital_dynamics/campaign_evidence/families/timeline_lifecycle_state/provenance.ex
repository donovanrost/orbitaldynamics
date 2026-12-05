defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.Provenance do
  @moduledoc """
  The provenance stage of the timeline lifecycle state family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    planned_activity_count realized_activity_count recordable_count preserved_count
    review_required_count duplicate_timeline_identity_count invalid_activity_input_count
    transition_application_provenance_count
  )
  @source_maps ~w(source_summary_model_counts source_summary_schema_contract_counts)
  @evidence_maps ~w(
    transition_decision_counts planned_status_category_counts realized_status_category_counts
    planned_approval_category_counts realized_approval_category_counts
  )
  @provenance_maps ~w(
    transition_application_provenance_helper_counts
    transition_application_provenance_category_counts
    transition_application_provenance_operator_action_reason_counts
  )
  @review_maps ~w(
    review_timeline_ids_by_required_operator_action
    review_timeline_ids_by_status_transition_category
    review_timeline_ids_by_approval_transition_category
  )
  @other_maps ~w(
    required_operator_action_counts import_action_counts status_transition_category_counts
    approval_transition_category_counts
  )
  @lists ~w(
    invalid_activity_input_ids recordable_timeline_ids preserved_timeline_ids
    review_timeline_ids review_activity_ids
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_lifecycle_state_summary",
      name: "timeline_lifecycle_state",
      replay: %{
        contract: "timeline_lifecycle_state_summary.v1",
        assumptions: [
          "timeline_lifecycle_application",
          "timeline_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@source_maps, &{&1, :nonempty_map}) ++
             Enum.map(
               @evidence_maps ++ @provenance_maps ++ @review_maps ++ @other_maps,
               &{&1, :map}
             ) ++
             Enum.map(@lists, &{&1, :list}) ++ [{"review_routing", :strict_map}]}
        ],
        flags: [
          {:evidence,
           [
             {:positive_sum,
              ~w(source_report_row_count planned_activity_count realized_activity_count)},
             {:any_nonempty_map, @evidence_maps},
             {:positive, "transition_application_provenance_count"},
             {:any_nonempty_map, @provenance_maps}
           ]},
          {:review,
           [
             {:positive_sum, ~w(review_required_count duplicate_timeline_identity_count
                 invalid_activity_input_count)},
             {:map_except, "required_operator_action_counts", ["none"]},
             {:any_nonempty_list,
              ~w(review_timeline_ids review_activity_ids invalid_activity_input_ids)},
             {:any_nonempty_map, @review_maps ++ ["review_routing"]}
           ]},
          {:recordable,
           [
             {:positive, "recordable_count"},
             {:any_present, ["recordable_timeline_ids"]},
             {:positive_at, "transition_decision_counts", "record"}
           ]},
          {:preservation,
           [
             {:positive, "preserved_count"},
             {:any_present, ["preserved_timeline_ids"]},
             {:positive_at, "transition_decision_counts", "none"}
           ]},
          {"branch_local_timeline_lifecycle_state_pressure",
           [{:flag, :evidence}, {:flag, :review}, {:flag, :recordable}, {:flag, :preservation}]},
          {"branch_local_lifecycle_review_pressure", [{:flag, :review}]},
          {"branch_local_lifecycle_recordable_pressure", [{:flag, :recordable}]},
          {"branch_local_lifecycle_preservation_pressure", [{:flag, :preservation}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_lifecycle_state_",
        identity: true,
        flags: ~w(
          branch_local_timeline_lifecycle_state_pressure branch_local_lifecycle_review_pressure
          branch_local_lifecycle_recordable_pressure branch_local_lifecycle_preservation_pressure
        ),
        fields:
          [{"review_routing", :field}] ++
            Enum.map(@counts, &{&1, :count}) ++
            Enum.map(
              @source_maps ++
                ~w(transition_decision_counts required_operator_action_counts import_action_counts
                   planned_status_category_counts realized_status_category_counts
                   planned_approval_category_counts realized_approval_category_counts
                   status_transition_category_counts approval_transition_category_counts) ++
                @provenance_maps,
              &{&1, :merge_count_maps}
            ) ++
            Enum.map(@lists, &{&1, :merge_string_lists}) ++
            Enum.map(@review_maps, &{&1, :merge_string_list_maps})
      }
    }
  end
end
