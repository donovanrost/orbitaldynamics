defmodule Orbital.ReplanningEvidence.Families.Risk.Declarations do
  @moduledoc """
  The risk declarations of the non-timeline families whose rows are pure data (see
  `Orbital.Lineage.Risk`), as one table keyed by family. Families whose rows derive values with
  functions keep their own `Families.<Family>.Risk` module; the timeline families are in
  `Risk.Declarations.Timeline`. `Orbital.ReplanningEvidence.Families.Risk` reads them all.
  """

  alias Orbital.ReplanningEvidence.Families.RiskSeverity

  @declarations [
    candidate_diff: %{
      gate: [[{true, "branch_local_diff_pressure"}]],
      suppressed_by: {:ref, :candidate_diff_event},
      rows: [
        %{
          name: :candidate_diff,
          copy: ~w(
      assumptions branch_local_invalidated_candidate_pressure
      branch_local_new_candidate_pressure branch_local_semantic_change_pressure
      candidate_diff_candidate_id_counts candidate_diff_changed_field_counts
      candidate_diff_ground_station_counts contract diff_reason_counts
      invalidated_candidate_count invalidated_reason_counts new_candidate_count
      retained_candidate_count semantic_change_reason_counts source_report_count
      source_report_paths source_report_row_count trust_boundaries
      trust_boundary_status
    ),
          fields: %{
            "feedback_scope" => {:const, "candidate_diff"},
            "feedback_source" => {:const, "candidate_source.candidate_diff_replay_summary"},
            "reason" =>
              {:const,
               "candidate source candidate-diff replay reports new, invalidated, semantic-change, candidate-routing, or station-routing pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "candidate_diff_pressure"}
          }
        }
      ]
    },
    candidate_rejection: %{
      gate: [
        [{true, "branch_local_rejection_pressure"}],
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_invalid_input_pressure"},
          {:positive, "rejected_count"}
        ]
      ],
      suppressed_by: {:ref, :candidate_rejection},
      rows: [
        %{
          name: :candidate_rejection,
          copy: ~w(
      branch_local_invalid_input_pressure branch_local_review_pressure
      candidate_rejection_candidate_id_counts
      candidate_rejection_ground_station_counts invalid_candidate_input_count
      rejected_count rejection_reason_counts required_operator_action_counts
      reviewable_count source_report_count source_report_paths source_report_row_count
      trust_boundaries
    ),
          keys: %{
            "candidate_ids" => "candidate_rejection_candidate_id_counts",
            "ground_station_ids" => "candidate_rejection_ground_station_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "candidate_rejection"},
            "feedback_source" => {:const, "candidate_source.candidate_rejection_replay_summary"},
            "reason" =>
              {:const,
               "candidate source candidate-rejection replay reports rejected, reviewable, or invalid candidate pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "candidate_rejection_pressure"}
          }
        }
      ]
    },
    command_window: %{
      gate: [[{true, "branch_local_command_window_pressure"}]],
      suppressed_by: %{"feedback_scope" => "command_window"},
      rows: [
        %{
          name: :command_window,
          copy: ~w(
      activity_ids_by_direction assumptions branch_local_command_feedback_pressure
      branch_local_command_window_action_pressure command_feedback_count
      direction_counts direction_routing input_keys required_operator_action_counts
      source_report_count source_report_paths source_report_row_count trust_boundaries
      trust_boundary_status window_ids_by_direction
    ),
          fields: %{
            "feedback_scope" => {:const, "command_window"},
            "feedback_source" => {:const, "candidate_source.command_window_replay_summary"},
            "reason" =>
              {:const,
               "candidate source command-window replay reports command feedback, routing, or operator-action pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "command_window_pressure"}
          }
        }
      ]
    },
    contact_filter: %{
      gate: [
        [{true, "branch_local_contact_filter_pressure"}],
        [
          {true, "branch_local_candidate_suppression_pressure"},
          {true, "branch_local_invalid_contact_input_pressure"},
          {true, "branch_local_station_suppression_pressure"}
        ]
      ],
      suppressed_by: {:ref, :contact_filter},
      rows: [
        %{
          name: :contact_filter,
          copy: ~w(
      branch_local_candidate_suppression_pressure
      branch_local_invalid_contact_input_pressure
      branch_local_station_suppression_pressure contact_ids_by_direction
      contact_ids_by_suppressed_reason direction_counts direction_routing
      invalid_contact_input_count invalid_contact_input_ids source_report_count
      source_report_paths source_report_row_count
      station_suppression_availability_counts
      station_suppression_contact_ids_by_availability
      station_suppression_contact_ids_by_ground_station
      station_suppression_contact_ids_by_status station_suppression_count
      station_suppression_ground_station_counts
      station_suppression_station_calendar_entry_ids_by_availability
      station_suppression_station_calendar_entry_ids_by_ground_station
      station_suppression_station_calendar_entry_ids_by_status
      station_suppression_station_calendar_provider_entry_ids_by_availability
      station_suppression_station_calendar_provider_entry_ids_by_ground_station
      station_suppression_station_calendar_provider_entry_ids_by_status
      station_suppression_station_reservation_ids_by_availability
      station_suppression_station_reservation_ids_by_ground_station
      station_suppression_station_reservation_ids_by_status
      station_suppression_status_counts suppressed_candidate_count
      suppressed_reason_counts trust_boundaries
    ),
          keys: %{
            "ground_station_ids" => "station_suppression_ground_station_counts",
            "station_availabilities" => "station_suppression_availability_counts"
          },
          fields: %{
            "directions" => {:union, [{:keys, "direction_counts"}, {:copy, "directions"}]},
            "feedback_scope" => {:const, "contact_filter"},
            "feedback_source" => {:const, "candidate_source.contact_filter_replay_summary"},
            "reason" =>
              {:const,
               "candidate source contact-filter replay reports suppressed candidates, invalid contact inputs, or station suppression"},
            "severity" => {:const, "medium"},
            "type" => {:const, "downlink_completion_gap"}
          }
        }
      ]
    },
    link_capacity: %{
      suppressed_by: {:ref, :link_capacity},
      gate: [
        [{true, "branch_local_link_capacity_pressure"}],
        [
          {true, "branch_local_downlink_shortfall_pressure"},
          {true, "branch_local_actual_throughput_pressure"},
          {true, "branch_local_capacity_adjusted_throughput_pressure"}
        ]
      ],
      rows: [
        %{
          name: :link_capacity,
          fields:
            Map.merge(
              Map.new(
                ~w(
      source_report_count source_report_row_count source_report_paths
      selected_shortfall_row_count actual_shortfall_row_count
      actual_throughput_row_count capacity_adjusted_throughput_row_count
      capacity_adjusted_throughput_mb_total
      selected_capacity_adjusted_throughput_mb_total
      unused_capacity_adjusted_throughput_mb_total contact_ids_by_ground_station
      source_window_ids_by_ground_station station_calendar_entry_ids_by_ground_station
      station_calendar_provider_entry_ids_by_ground_station selected_contact_ids
      selected_source_window_ids selected_station_calendar_entry_ids
      selected_station_calendar_provider_entry_ids actual_throughput_contact_ids
      actual_throughput_source_window_ids actual_throughput_station_calendar_entry_ids
      actual_throughput_station_calendar_provider_entry_ids
      downlink_requirement_status_counts contact_ids_by_requirement_status
      source_window_ids_by_requirement_status
      station_calendar_entry_ids_by_requirement_status
      station_calendar_provider_entry_ids_by_requirement_status direction_routing
      branch_local_capacity_adjusted_throughput_pressure
      branch_local_downlink_shortfall_pressure branch_local_actual_throughput_pressure
      trust_boundaries
    ),
                &{&1, {:copy, &1}}
              ),
              %{
                "type" => {:const, "downlink_completion_gap"},
                "severity" => {:const, "medium"},
                "reason" =>
                  {:const,
                   "candidate source link-capacity replay reports downlink shortfall, actual-throughput, or capacity-adjusted pressure"},
                "ground_station_ids" => {:keys, "ground_station_counts"},
                "directions" => {:keys_and_list, "direction_counts", "directions"},
                "spacecraft_ids" => {:keys, "spacecraft_counts"},
                "feedback_source" => {:const, "candidate_source.link_capacity_replay_summary"},
                "feedback_scope" => {:const, "link_capacity"}
              }
            )
        }
      ]
    },
    maneuver_review: %{
      gate: [[{true, "branch_local_maneuver_review_pressure"}]],
      suppressed_by: %{"feedback_scope" => "maneuver_review"},
      rows: [
        %{
          name: :maneuver_review,
          copy: ~w(
      assumptions branch_local_execution_uncertainty_pressure
      branch_local_maneuver_action_pressure branch_local_maneuver_feedback_pressure
      branch_local_maneuver_routing_pressure execution_uncertainty_declared_count
      execution_uncertainty_missing_count input_keys maneuver_id_counts
      maneuver_success_feedback_count required_operator_action_counts
      source_report_count source_report_paths source_report_row_count trust_boundaries
      trust_boundary_status
    ),
          fields: %{
            "feedback_scope" => {:const, "maneuver_review"},
            "feedback_source" => {:const, "candidate_source.maneuver_review_replay_summary"},
            "reason" =>
              {:const,
               "candidate source maneuver-review replay reports maneuver feedback, execution-uncertainty, routing, or operator-action pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "maneuver_review_pressure"}
          }
        }
      ]
    },
    model_acceptance: %{
      gate: [
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_blocking_pressure"},
          {true, "branch_local_unknown_model_pressure"},
          {:positive, "review_required_count"},
          {:positive, "blocked_count"},
          {:positive, "unknown_model_count"}
        ]
      ],
      suppressed_by: {:ref, :model_acceptance},
      rows: [
        %{
          name: :model_acceptance,
          copy: ~w(
      accepted_count blocked_count branch_local_blocking_pressure
      branch_local_review_pressure branch_local_unknown_model_pressure
      intended_use_counts model_count model_ids_by_intended_use model_ids_by_status
      model_ids_by_validation_level review_required_count source_report_count
      source_report_paths source_report_record_count source_report_row_count
      status_counts trust_boundaries trust_boundary_status unknown_model_count
      validation_level_counts
    ),
          keys: %{
            "intended_uses" => "intended_use_counts",
            "validation_levels" => "validation_level_counts"
          },
          bind: [
            statuses:
              {:union,
               [
                 {:keys, "status_counts"},
                 {:keys, "model_ids_by_status"},
                 {:tokens,
                  [
                    {"blocked_count", "blocked"},
                    {"review_required_count", "review_required"},
                    {"accepted_count", "accepted"}
                  ]}
               ]},
            levels: {:keys, "validation_level_counts"}
          ],
          fields: %{
            "feedback_key" => {:const, "model_acceptance"},
            "feedback_scope" => {:const, "model_acceptance"},
            "feedback_source" => {:const, "candidate_source.model_acceptance_replay_summary"},
            "model_acceptance_status" =>
              {:priority, {:bound, :statuses}, RiskSeverity.priority()},
            "model_acceptance_statuses" => {:bound, :statuses},
            "model_ids" =>
              {:union,
               [
                 {:values, "model_ids_by_status"},
                 {:values, "model_ids_by_validation_level"},
                 {:values, "model_ids_by_intended_use"}
               ]},
            "model_status" => {:priority, {:bound, :statuses}, RiskSeverity.priority()},
            "reason" =>
              {:const,
               "candidate source model-acceptance replay reports review, blocking, or unknown-model pressure"},
            "severity" =>
              {:if_any_in, [{:priority, {:bound, :statuses}, RiskSeverity.priority()}],
               RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "model_acceptance_pressure"},
            "validation_level" => {:priority, {:bound, :levels}, RiskSeverity.priority()}
          }
        }
      ]
    },
    objective_gap: %{
      gate: [[{true, "branch_local_objective_gap_pressure"}]],
      suppressed_by: {:ref, :objective_gap_event},
      rows: [
        %{
          name: :objective_gap,
          copy: ~w(
      assumptions branch_local_collection_latency_gap_pressure
      branch_local_downlink_gap_pressure branch_local_objective_status_pressure
      branch_local_routing_pressure branch_local_score_term_pressure
      branch_local_target_gap_pressure collection_counts
      collection_latency_gap_row_count contracts downlink_gap_row_count
      ground_station_counts objective_satisfaction_gap_row_count
      objective_satisfaction_objective_type_counts
      objective_satisfaction_status_counts
      objective_tradeoff_collection_latency_gap_row_count
      objective_tradeoff_downlink_gap_row_count
      objective_tradeoff_target_gap_row_count routed_gap_signal_count
      score_term_collection_latency_gap_row_count score_term_downlink_gap_row_count
      score_term_key_counts score_term_target_gap_row_count source_activity_id_counts
      source_report_count source_report_paths source_report_row_count target_counts
      target_gap_row_count trust_boundaries trust_boundary_status_counts
    ),
          fields: %{
            "feedback_scope" => {:const, "objective_gap"},
            "feedback_source" => {:const, "candidate_source.objective_gap_replay_summary"},
            "reason" =>
              {:const,
               "candidate source objective-gap replay reports downlink, target, collection-latency, status, score-term, or routing pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "objective_gap_pressure"}
          }
        }
      ]
    },
    operational_readiness: %{
      gate: [
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_import_pressure"},
          {true, "branch_local_execution_boundary_pressure"},
          {:positive, "review_gate_count"},
          {:positive, "blocked_gate_count"},
          {:positive, "non_passed_gate_count"}
        ]
      ],
      suppressed_by: {:ref, :operational_readiness_event},
      rows: [
        %{
          name: :operational_readiness,
          copy: ~w(
      analysis_gate_count analysis_only_gate_ids blocked_gate_count blocked_gate_ids
      branch_local_execution_boundary_pressure branch_local_import_pressure
      branch_local_review_pressure gate_classification_counts gate_count
      gate_status_counts non_passed_gate_count non_passed_gate_ids passed_gate_count
      review_gate_count review_required_gate_ids source_report_paths trust_boundaries
    ),
          keys: %{
            "gate_classifications" => "gate_classification_counts",
            "gate_statuses" => "gate_status_counts",
            "import_classifications" => "import_classification_counts",
            "operational_readiness_statuses" => "status_counts",
            "readiness_levels" => "readiness_level_counts"
          },
          bind: [
            levels: {:keys, "readiness_level_counts"},
            imports: {:keys, "import_classification_counts"},
            statuses: {:keys, "status_counts"},
            level: {:priority, {:bound, :levels}, RiskSeverity.priority()},
            import: {:priority, {:bound, :imports}, RiskSeverity.priority()},
            status: {:priority, {:bound, :statuses}, RiskSeverity.priority()}
          ],
          fields: %{
            "feedback_scope" => {:const, "operational_readiness"},
            "feedback_source" =>
              {:const, "candidate_source.operational_readiness_replay_summary"},
            "import_classification" => {:bound, :import},
            "operational_readiness_status" => {:bound, :status},
            "readiness_level" => {:bound, :level},
            "reason" =>
              {:const,
               "candidate source operational-readiness replay reports review, blocked, analysis-only, or import-boundary pressure"},
            "severity" =>
              {:if_any_in, [{:bound, :level}, {:bound, :import}, {:bound, :status}],
               RiskSeverity.blocked(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "operational_readiness_pressure"}
          }
        }
      ]
    },
    operational_timeline: %{
      gate: [[{true, "branch_local_operational_timeline_pressure"}]],
      suppressed_by: {:ref, :operational_timeline_event},
      rows: [
        %{
          name: :operational_timeline,
          copy: ~w(
      activity_id_counts activity_status_counts approval_status_counts assumptions
      branch_local_activity_routing_pressure branch_local_feedback_pressure
      branch_local_integrity_pressure branch_local_station_reservation_pressure
      scheduler_handoff_status_counts command_feedback_count contact_feedback_count
      contract dependency_integrity_issue_count exclusivity_integrity_issue_count
      input_keys maneuver_feedback_count observation_feedback_count
      operational_kind_counts required_operator_action_counts source_report_count
      source_report_paths source_report_row_count
      station_reservation_evidence_row_count
      station_reservation_expiration_evidence_row_count
      station_throughput_feedback_count timeline_integrity_issue_count
      timeline_integrity_issue_type_counts trust_boundaries trust_boundary_status
    ),
          fields: %{
            "feedback_scope" => {:const, "operational_timeline"},
            "feedback_source" => {:const, "candidate_source.operational_timeline_replay_summary"},
            "reason" =>
              {:const,
               "candidate source operational-timeline replay reports operational feedback, activity-routing, status, approval, import, integrity, or station-reservation pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "operational_timeline_pressure"}
          }
        }
      ]
    },
    provider_counteroffer: %{
      gate: [
        [{true, "branch_local_counteroffer_pressure"}],
        [
          {true, "branch_local_counteroffer_review_pressure"},
          {true, "branch_local_counteroffer_cost_pressure"},
          {true, "branch_local_counteroffer_timing_pressure"},
          {true, "branch_local_counteroffer_lock_pressure"},
          {true, "branch_local_counteroffer_import_readiness_pressure"},
          {true, "branch_local_plan_impact_pressure"}
        ]
      ],
      suppressed_by: {:ref, :provider_counteroffer},
      rows: [
        %{
          name: :provider_counteroffer,
          copy: ~w(
      affected_provider_entry_ids affected_station_calendar_entry_ids
      branch_local_counteroffer_cost_pressure
      branch_local_counteroffer_import_readiness_pressure
      branch_local_counteroffer_lock_pressure
      branch_local_counteroffer_review_pressure
      branch_local_counteroffer_timing_pressure branch_local_plan_impact_pressure
      cost_delta_counteroffer_ids counteroffer_cost_delta_count
      counteroffer_cost_delta_total counteroffer_duration_delta_count
      counteroffer_end_delta_count counteroffer_ids_by_import_status
      counteroffer_ids_by_lock_deadline_status
      counteroffer_ids_by_required_import_action counteroffer_lock_deadline_count
      counteroffer_lock_deadline_status_counts counteroffer_negotiation_state_counts
      counteroffer_review_status_counts counteroffer_start_delta_count
      counteroffer_status_counts counteroffer_timing_shift_count
      earliest_counteroffer_lock_deadline_s impact_counteroffer_ids
      import_classification_counts import_readiness_status_counts
      import_readiness_summary_count no_import_required_counteroffer_ids
      plan_impact_status_counts plan_impact_summary_count
      provider_counteroffer_import_status_counts required_operator_action_counts
      review_counteroffer_ids review_summary_count reviewable_count
      source_report_count source_report_paths source_report_row_count
      timing_shift_counteroffer_ids trust_boundaries
    ),
          fields: %{
            "counteroffer_ids" =>
              {:union,
               [
                 {:copy, "review_counteroffer_ids"},
                 {:copy, "impact_counteroffer_ids"},
                 {:copy, "timing_shift_counteroffer_ids"},
                 {:copy, "cost_delta_counteroffer_ids"},
                 {:values, "counteroffer_ids_by_import_status"},
                 {:values, "counteroffer_ids_by_required_import_action"},
                 {:values, "counteroffer_ids_by_lock_deadline_status"}
               ]},
            "feedback_scope" => {:const, "provider_counteroffer"},
            "feedback_source" =>
              {:const, "candidate_source.provider_counteroffer_replay_summary"},
            "reason" =>
              {:const,
               "candidate source provider-counteroffer replay reports review, cost, timing, lock, import-readiness, or plan-impact pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "provider_counteroffer_review"}
          }
        }
      ]
    },
    quality_gate: %{
      gate: [
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_import_pressure"},
          {:positive, "review_gate_count"},
          {:positive, "blocked_gate_count"},
          {:positive, "non_passed_gate_count"}
        ]
      ],
      suppressed_by: {:ref, :quality_gate_event},
      rows: [
        %{
          name: :quality_gate,
          copy: ~w(
      analysis_gate_count analysis_only_gate_ids analysis_only_quality_gate_row_ids
      blocked_gate_count blocked_gate_ids blocked_quality_gate_row_ids
      branch_local_import_pressure branch_local_review_pressure
      gate_classification_counts gate_count gate_status_counts non_passed_gate_count
      non_passed_gate_ids non_passed_quality_gate_row_ids passed_gate_count
      review_gate_count review_required_gate_ids review_required_quality_gate_row_ids
      source_report_paths trust_boundaries
    ),
          keys: %{
            "gate_classifications" => "gate_classification_counts",
            "import_classifications" => "import_classification_counts",
            "quality_gate_statuses" => "gate_status_counts",
            "readiness_levels" => "readiness_level_counts"
          },
          bind: [
            levels: {:keys, "readiness_level_counts"},
            imports: {:keys, "import_classification_counts"},
            gate_statuses: {:keys, "gate_status_counts"},
            gate_classes: {:keys, "gate_classification_counts"},
            level: {:priority, {:bound, :levels}, RiskSeverity.priority()},
            import: {:priority, {:bound, :imports}, RiskSeverity.priority()},
            gate_status: {:priority, {:bound, :gate_statuses}, RiskSeverity.priority()},
            gate_class: {:priority, {:bound, :gate_classes}, RiskSeverity.priority()}
          ],
          fields: %{
            "feedback_scope" => {:const, "quality_gate"},
            "feedback_source" => {:const, "candidate_source.quality_gate_replay_summary"},
            "gate_classification" => {:bound, :gate_class},
            "import_classification" => {:bound, :import},
            "quality_gate_status" => {:bound, :gate_status},
            "readiness_level" => {:bound, :level},
            "reason" =>
              {:const,
               "candidate source quality-gate replay reports review, blocked, analysis-only, or import-boundary pressure"},
            "severity" =>
              {:if_any_in,
               [
                 {:bound, :level},
                 {:bound, :import},
                 {:bound, :gate_status},
                 {:bound, :gate_class}
               ], RiskSeverity.blocked(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "quality_gate_pressure"}
          }
        }
      ]
    },
    schema_validation: %{
      gate: [
        [
          {true, "branch_local_validation_pressure"},
          {true, "branch_local_schema_error_pressure"},
          {true, "branch_local_schema_warning_pressure"},
          {true, "branch_local_remediation_pressure"},
          {:positive, "error_count"},
          {:positive, "warning_count"},
          {:positive, "remediation_count"}
        ]
      ],
      suppressed_by: {:ref, :schema_validation},
      rows: [
        %{
          name: :schema_validation,
          copy: ~w(
      branch_local_remediation_pressure branch_local_schema_error_pressure
      branch_local_schema_warning_pressure branch_local_validation_pressure
      error_count remediation_action_counts remediation_category_counts
      remediation_count remediation_path_counts source_report_count
      source_report_paths source_report_row_count status_counts trust_boundaries
      trust_boundary_status validated_contract_counts validation_mode_counts
      warning_count
    ),
          keys: %{
            "remediation_actions" => "remediation_action_counts",
            "remediation_categories" => "remediation_category_counts",
            "remediation_paths" => "remediation_path_counts",
            "validated_contracts" => "validated_contract_counts",
            "validation_modes" => "validation_mode_counts"
          },
          bind: [
            statuses:
              {:union,
               [
                 {:keys, "status_counts"},
                 {:tokens,
                  [
                    {"error_count", "fail"},
                    {"warning_count", "warning"},
                    {"remediation_count", "warning"}
                  ]}
               ]},
            modes: {:keys, "validation_mode_counts"},
            contracts: {:keys, "validated_contract_counts"},
            actions: {:keys, "remediation_action_counts"},
            categories: {:keys, "remediation_category_counts"},
            issue_severity:
              {:cond,
               [
                 {[{:positive, "error_count"}], {:const, "error"}},
                 {[{:positive, "warning_count"}], {:const, "warning"}}
               ], {:const, nil}}
          ],
          fields: %{
            "feedback_key" => {:const, "schema_validation"},
            "feedback_scope" => {:const, "schema_validation"},
            "feedback_source" => {:const, "candidate_source.schema_validation_replay_summary"},
            "issue_severity" => {:bound, :issue_severity},
            "reason" =>
              {:const,
               "candidate source schema-validation replay reports failing, warning, or remediation pressure"},
            "remediation_action" => {:priority, {:bound, :actions}, RiskSeverity.priority()},
            "remediation_category" => {:priority, {:bound, :categories}, RiskSeverity.priority()},
            "severity" =>
              {:if_any_in,
               [
                 {:priority, {:bound, :statuses}, RiskSeverity.priority()},
                 {:bound, :issue_severity}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "schema_validation_pressure"},
            "validated_contract" => {:priority, {:bound, :contracts}, RiskSeverity.priority()},
            "validation_mode" => {:priority, {:bound, :modes}, RiskSeverity.priority()},
            "validation_status" => {:priority, {:bound, :statuses}, RiskSeverity.priority()},
            "validation_statuses" => {:bound, :statuses}
          }
        }
      ]
    },
    station_calendar: %{
      gate: [
        [{true, "branch_local_station_calendar_pressure"}],
        [
          {true, "branch_local_affected_contact_pressure"},
          {true, "branch_local_provider_contention_pressure"},
          {true, "branch_local_station_availability_pressure"}
        ]
      ],
      suppressed_by: {:ref, :station_calendar},
      rows: [
        %{
          name: :station_calendar,
          copy: ~w(
      affected_contact_availability_counts affected_contact_count
      affected_contact_ground_station_counts affected_contact_ids
      affected_station_calendar_entry_ids affected_station_reservation_ids
      branch_local_affected_contact_pressure branch_local_provider_contention_pressure
      branch_local_station_availability_pressure contact_ids_by_availability
      contact_ids_by_direction contact_ids_by_ground_station
      contact_ids_by_reserved_by contact_ids_by_status direction_counts
      direction_routing earliest_station_reservation_expires_at_s
      minimum_station_capacity_fraction
      provider_calendar_contention_capacity_fractions
      provider_calendar_contention_capacity_fractions_by_direction
      provider_calendar_contention_capacity_fractions_by_ground_station
      provider_calendar_contention_capacity_fractions_by_provider
      provider_calendar_contention_direction_counts
      provider_calendar_contention_ground_station_counts
      provider_calendar_contention_group_count provider_calendar_contention_group_ids
      provider_calendar_contention_group_ids_by_direction
      provider_calendar_contention_minimum_capacity_fraction
      provider_calendar_contention_provider_counts
      provider_calendar_contention_provider_entry_ids
      provider_calendar_contention_provider_entry_ids_by_direction
      provider_calendar_contention_source_entry_ids
      provider_calendar_contention_source_entry_ids_by_direction reserved_by_counts
      source_report_count source_report_paths source_report_row_count
      station_calendar_entry_ids_by_availability
      station_calendar_entry_ids_by_direction
      station_calendar_entry_ids_by_ground_station
      station_calendar_entry_ids_by_reserved_by station_calendar_entry_ids_by_status
      station_calendar_status_counts station_capacity_fractions
      station_capacity_fractions_by_availability
      station_capacity_fractions_by_direction
      station_capacity_fractions_by_ground_station
      station_capacity_fractions_by_status station_reservation_expires_at_s
      station_reservation_ids_by_availability station_reservation_ids_by_direction
      station_reservation_ids_by_ground_station station_reservation_ids_by_reserved_by
      station_reservation_ids_by_status trust_boundaries
    ),
          keys: %{
            "affected_contact_availabilities" => "affected_contact_availability_counts",
            "station_calendar_statuses" => "station_calendar_status_counts"
          },
          fields: %{
            "directions" =>
              {:union,
               [
                 {:keys, "direction_counts"},
                 {:keys, "provider_calendar_contention_direction_counts"}
               ]},
            "feedback_scope" => {:const, "station_calendar"},
            "feedback_source" => {:const, "candidate_source.station_calendar_replay_summary"},
            "ground_station_ids" =>
              {:union,
               [
                 {:keys, "affected_contact_ground_station_counts"},
                 {:keys, "provider_calendar_contention_ground_station_counts"}
               ]},
            "reason" =>
              {:const,
               "candidate source station-calendar replay reports affected-contact, provider-contention, or station-availability pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "station_calendar_pressure"}
          }
        }
      ]
    }
  ]

  @doc "The `{family, declaration}` pairs."
  @spec table() :: [{atom(), map()}]
  def table, do: @declarations
end
