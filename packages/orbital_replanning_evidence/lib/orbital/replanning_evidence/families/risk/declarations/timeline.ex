defmodule Orbital.ReplanningEvidence.Families.Risk.Declarations.Timeline do
  @moduledoc """
  The risk declarations of the timeline families whose rows are pure data (see
  `Orbital.ReplanningEvidence.Families.Risk.Declarations`).
  """

  @declarations [
    timeline_activity_precondition: %{
      gate: [[{true, "branch_local_timeline_activity_precondition_pressure"}]],
      suppressed_by: {:ref, :timeline_precondition},
      rows: [
        %{
          name: :timeline_activity_precondition,
          copy: ~w(
      blocked_precondition_count blocked_precondition_type_counts
      branch_local_activity_precondition_dependency_pressure
      branch_local_activity_precondition_exclusivity_pressure
      branch_local_activity_precondition_invalid_input_pressure
      branch_local_activity_precondition_review_pressure
      branch_local_activity_precondition_routing_pressure invalid_activity_input_count
      invalid_activity_input_reason_counts precondition_status_counts
      review_precondition_count review_precondition_type_counts source_report_count
      source_report_paths source_report_row_count trust_boundaries
    ),
          keys: %{
            "activity_ids" => "activity_id_counts",
            "allow_overlap_values" => "allow_overlap_counts",
            "blocked_precondition_types" => "blocked_precondition_type_counts",
            "dependency_activity_ids" => "dependency_activity_id_counts",
            "dependency_timeline_ids" => "dependency_timeline_id_counts",
            "duplicate_dependency_activity_ids" => "duplicate_dependency_activity_id_counts",
            "duplicate_dependency_timeline_ids" => "duplicate_dependency_timeline_id_counts",
            "duplicate_exclusivity_activity_ids" => "duplicate_exclusivity_activity_id_counts",
            "duplicate_exclusivity_timeline_ids" => "duplicate_exclusivity_timeline_id_counts",
            "exclusive_with_activity_ids" => "exclusive_with_activity_id_counts",
            "exclusive_with_timeline_ids" => "exclusive_with_timeline_id_counts",
            "invalid_activity_input_reasons" => "invalid_activity_input_reason_counts",
            "review_precondition_types" => "review_precondition_type_counts",
            "timeline_ids" => "timeline_id_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_activity_precondition"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_activity_precondition_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline activity-precondition replay reports blocked, review, dependency, exclusivity, or invalid-input pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_activity_precondition_review"}
          }
        }
      ]
    },
    timeline_activity_state: %{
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
          copy: ~w(
      import_action_counts required_operator_action_counts review_required_count
      source_report_row_count state_status_counts transition_decision_counts
      trust_boundaries
    ),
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
    },
    timeline_dependency_impact: %{
      gate: [[{true, "branch_local_timeline_dependency_impact_pressure"}]],
      suppressed_by: {:ref, :timeline_dependency_impact},
      rows: [
        %{
          name: :timeline_dependency_impact,
          copy: ~w(
      changed_source_activity_count changed_source_timeline_count
      dependency_impact_scope_counts dependency_impact_status_counts
      required_operator_action_counts source_report_row_count trust_boundaries
    ),
          keys: %{
            "dependent_activity_ids" => "dependent_activity_id_counts",
            "dependent_timeline_ids" => "dependent_timeline_id_counts",
            "impacted_dependency_activity_ids" => "impacted_dependency_activity_id_counts",
            "impacted_dependency_timeline_ids" => "impacted_dependency_timeline_id_counts",
            "impacted_exclusive_with_activity_ids" => "impacted_exclusive_activity_id_counts",
            "impacted_exclusive_with_timeline_ids" => "impacted_exclusive_timeline_id_counts",
            "impacted_source_activity_ids" => "impacted_source_activity_id_counts",
            "impacted_source_timeline_ids" => "impacted_source_timeline_id_counts",
            "required_operator_actions" => "required_operator_action_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_dependency_impact"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_dependency_impact_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline dependency-impact replay reports changed-source, dependency, exclusivity, or operator-review pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_dependency_impact"}
          }
        }
      ]
    },
    timeline_diff: %{
      gate: [[{true, "branch_local_timeline_diff_pressure"}]],
      suppressed_by: {:ref, :timeline_diff_event},
      rows: [
        %{
          name: :timeline_diff,
          copy: ~w(
      assumptions branch_local_activity_routing_pressure
      branch_local_changed_activity_pressure branch_local_duplicate_identity_pressure
      branch_local_operator_review_pressure branch_local_removed_activity_pressure
      changed_command_feedback_count changed_contact_feedback_count
      changed_downlink_shortfall_count changed_maneuver_feedback_count
      changed_observation_count changed_observation_quality_feedback_count contract
      diff_status_counts duplicate_replacement_timeline_identity_count
      duplicate_source_timeline_identity_count duplicate_timeline_identity_count
      duplicate_timeline_identity_scope_counts removed_downlink_count
      removed_observation_count replacement_activity_id_counts
      required_operator_action_counts source_activity_id_counts source_report_count
      source_report_paths source_report_row_count trust_boundaries
      trust_boundary_status
    ),
          fields: %{
            "feedback_scope" => {:const, "timeline_diff"},
            "feedback_source" => {:const, "candidate_source.timeline_diff_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline-diff replay reports duplicate-identity, removed/changed activity, operator-review, or activity-routing pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_diff_pressure"}
          }
        }
      ]
    },
    timeline_feedback: %{
      gate: [[{true, "branch_local_timeline_feedback_pressure"}]],
      suppressed_by: {:ref, :timeline_feedback_event},
      rows: [
        %{
          name: :timeline_feedback,
          copy: ~w(
      activity_id_counts assumptions branch_local_activity_routing_pressure
      branch_local_feedback_input_pressure branch_local_import_review_pressure
      branch_local_match_review_pressure branch_local_station_reservation_pressure
      scheduler_handoff_status_counts contract feedback_kind_counts input_keys
      match_strategy_counts source_report_count source_report_paths
      source_report_row_count station_reservation_evidence_row_count
      station_reservation_expiration_evidence_row_count status_counts trust_boundaries
      trust_boundary_status
    ),
          fields: %{
            "feedback_scope" => {:const, "timeline_feedback"},
            "feedback_source" => {:const, "candidate_source.timeline_feedback_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline-feedback replay reports feedback input, status, match, import, activity-routing, or station-reservation pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "timeline_feedback_pressure"}
          }
        }
      ]
    },
    timeline_integrity: %{
      gate: [[{true, "branch_local_timeline_integrity_pressure"}]],
      suppressed_by: {:ref, :timeline_integrity},
      rows: [
        %{
          name: :timeline_integrity,
          copy: ~w(
      branch_local_dependency_integrity_pressure
      branch_local_exclusivity_integrity_pressure
      branch_local_timeline_integrity_review_pressure dependency_issue_count
      exclusivity_issue_count operator_action_reason_counts
      required_operator_action_counts source_report_count source_report_paths
      source_report_row_count timeline_integrity_issue_count
      timeline_integrity_issue_type_counts timeline_integrity_review_count
      timeline_integrity_status_counts trust_boundaries
    ),
          keys: %{
            "dependency_cycle_activity_ids" => "dependency_cycle_activity_id_counts",
            "dependency_cycle_timeline_ids" => "dependency_cycle_timeline_id_counts",
            "dependency_order_violation_activity_ids" =>
              "dependency_order_violation_activity_id_counts",
            "dependency_order_violation_timeline_ids" =>
              "dependency_order_violation_timeline_id_counts",
            "exclusivity_violation_activity_ids" => "exclusivity_violation_activity_id_counts",
            "exclusivity_violation_groups" => "exclusivity_violation_group_counts",
            "exclusivity_violation_timeline_ids" => "exclusivity_violation_timeline_id_counts",
            "missing_dependency_activity_ids" => "missing_dependency_activity_id_counts",
            "missing_dependency_timeline_ids" => "missing_dependency_timeline_id_counts",
            "required_operator_actions" => "required_operator_action_counts",
            "review_activity_ids" => "review_activity_id_counts",
            "review_timeline_ids" => "review_timeline_id_counts",
            "self_dependency_activity_ids" => "self_dependency_activity_id_counts",
            "self_dependency_timeline_ids" => "self_dependency_timeline_id_counts",
            "timeline_integrity_issue_types" => "timeline_integrity_issue_type_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_integrity"},
            "feedback_source" => {:const, "candidate_source.timeline_integrity_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline-integrity replay reports dependency, exclusivity, or operator-review pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_integrity_issue"}
          }
        }
      ]
    },
    timeline_lifecycle_state: %{
      gate: [[{true, "branch_local_lifecycle_review_pressure"}]],
      suppressed_by: {:ref, :timeline_lifecycle_state_review},
      rows: [
        %{
          name: :timeline_lifecycle_state,
          copy: ~w(
      duplicate_timeline_identity_count import_action_counts
      invalid_activity_input_count invalid_activity_input_ids
      required_operator_action_counts review_activity_ids review_required_count
      review_timeline_ids source_report_count source_report_paths
      source_report_row_count trust_boundaries
    ),
          fields: %{
            "feedback_scope" => {:const, "timeline_lifecycle_state"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_lifecycle_state_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline lifecycle replay reports review, duplicate identity, or invalid activity pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_lifecycle_state_review"}
          }
        }
      ]
    },
    timeline_transition_application: %{
      gate: [[{true, "branch_local_timeline_transition_application_pressure"}]],
      suppressed_by: {:ref, :timeline_transition_application},
      rows: [
        %{
          name: :timeline_transition_application,
          copy: ~w(
      application_status_counts duplicate_replacement_timeline_identity_count
      duplicate_source_timeline_identity_count duplicate_timeline_identity_count
      duplicate_timeline_identity_scope_counts preserved_source_count
      recorded_replacement_count required_operator_action_counts review_required_count
      selected_activity_count source_application_count source_report_count
      transition_decision_counts trust_boundaries withheld_review_count
    ),
          keys: %{
            "review_activity_ids" => "review_activity_id_counts",
            "selected_activity_ids" => "selected_activity_id_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_transition_application"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_transition_application_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline transition-application replay reports selected, review, withhold, preserved, or duplicate-identity pressure"},
            "required_operator_actions" =>
              {:keys_except, "required_operator_action_counts", ["none"]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_transition_application_pressure"}
          }
        }
      ]
    }
  ]

  @doc "The `{family, declaration}` pairs."
  @spec table() :: [{atom(), map()}]
  def table, do: @declarations
end
