defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityState.Risk do
  @moduledoc """
  The risk of a timeline_activity_state provenance summary: timeline activity-state review pressure.
  """

  @copied ~w(
    import_action_counts required_operator_action_counts review_required_count
    source_report_row_count state_status_counts transition_decision_counts
    trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_activity_state_review_pressure"},
          {true, "branch_local_activity_state_action_pressure"},
          {:nonempty_map, "transition_decision_counts"},
          {:nonempty_map, "required_operator_action_counts"},
          {:nonempty_map, "import_action_counts"}
        ]
      ],
      suppressed_by: {:ref, :timeline_activity_lifecycle_state_review},
      rows: [
        %{
          name: :timeline_activity_state,
          copy: @copied,
          keys: %{
            "activity_ids" => "activity_id_counts",
            "import_actions" => "import_action_counts",
            "required_operator_actions" => "required_operator_action_counts",
            "review_activity_ids" => "review_activity_id_counts",
            "timeline_ids" => "timeline_id_counts",
            "transition_decisions" => "transition_decision_counts"
          },
          fields: %{
            "action_routing_activity_ids" =>
              {:union, [{:nested_values, "action_routing", "activity_ids"}]},
            "action_routing_timeline_ids" =>
              {:union, [{:nested_values, "action_routing", "timeline_ids"}]},
            "approval_transition_categories" =>
              {:union, [{:nested_values, "action_routing", "approval_transition_categories"}]},
            "feedback_scope" => {:const, "timeline_activity_state"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_activity_state_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline activity-state replay reports review, action, routing, or state-transition pressure"},
            "severity" => {:const, "high"},
            "status_transition_categories" =>
              {:union, [{:nested_values, "action_routing", "status_transition_categories"}]},
            "type" => {:const, "timeline_activity_lifecycle_state_review"}
          }
        }
      ]
    }
  end
end
