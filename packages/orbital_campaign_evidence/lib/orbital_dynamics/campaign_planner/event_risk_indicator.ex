defmodule OrbitalDynamics.CampaignPlanner.EventRiskIndicator do
  @moduledoc """
  The risk indicators a branch event yields.

  `declarations/0` maps an event `"type"` to its indicator rows: a list of `Orbital.Lineage.Risk` row
  declarations over the event, or `{:fun, fun}` (`fun.(event)` returns the indicators) for the few events that
  need code (`EventRiskIndicator.Hooks`). Event types the table does not name yield no indicators.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity
  alias OrbitalDynamics.CampaignPlanner.BranchEventNormalizer
  alias OrbitalDynamics.CampaignPlanner.EventRiskIndicator.Hooks
  alias OrbitalDynamics.CampaignPlanner.PressureRiskFields
  alias Orbital.Lineage.Risk

  @doc "The indicators of `event` (`[]` for an event type without a declaration)."
  @spec indicators(map()) :: [map()]
  def indicators(%{"type" => type} = event) do
    case Map.get(declarations(), type) do
      nil -> []
      {:fun, hook} -> hook.(event)
      rows -> Risk.rows(%{gate: [], rows: rows}, event)
    end
  end

  def indicators(_event), do: []

  @doc "Event type => rows (or hook)."
  def declarations do
    %{
      "approval_boundary_pressure" => [
        %{
          copy: PressureRiskFields.fields(:approval_boundary),
          fields: %{
            "reason" =>
              {:first,
               [
                 {:copy, "approval_boundary_reason"},
                 {:copy, "reason"},
                 {:const, "approval boundary pressure requires operator review before automation"}
               ]},
            "severity" => {:first, [{:copy, "severity"}, {:const, "medium"}]},
            "type" => {:const, "approval_boundary_pressure"}
          }
        }
      ],
      "candidate_rejection_pressure" => [
        %{
          copy: PressureRiskFields.fields(:candidate_rejection),
          fields: %{
            "reason" =>
              {:text,
               [
                 "candidate ",
                 {:copy, "candidate_id"},
                 " has rejection evidence requiring operator review"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "candidate_rejection_pressure"}
          }
        }
      ],
      "command_success_feedback" => [
        %{
          copy: ~w(
            activity_id changed_fields command_identity_mismatch_fields command_result
            command_success_factor derivation_reasons direction direction_match_status
            ends_at_s feedback_key feedback_scope feedback_source ground_station_id
            ground_station_match_status planned_direction planned_ground_station_id
            planned_source_window_id realized_direction realized_ground_station_id
            realized_source_window_id realized_status replacement_activity_id
            required_operator_action requires_operator_review scenario_id source_activity_id
            source_activity_ids source_window_id source_window_match_status starts_at_s
            status_transition timeline_id transition_category transition_reason
            transition_type trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "command ",
                 {:copy, "activity_id"},
                 " success feedback factor ",
                 {:copy, "command_success_factor"},
                 " reduces branch confidence"
               ]},
            "severity" => {:const, "medium"},
            "type" => {:const, "command_success_rate_low"},
            "value" => {:copy, "command_success_factor"}
          }
        }
      ],
      "contact_success_feedback" => [
        %{
          copy: ~w(
            activity_id bit_error_rate carrier_lock changed_fields
            contact_identity_mismatch_fields contact_result contact_success_factor
            derivation_reasons direction direction_match_status eb_no_db feedback_key
            feedback_scope feedback_source frame_loss_rate ground_station_match_status
            link_margin_db link_quality_status packet_loss_rate planned_direction
            planned_ground_station_id planned_source_window_id realized_direction
            realized_ground_station_id realized_source_window_id realized_status
            replacement_activity_id required_operator_action requires_operator_review
            scenario_id snr_db source_activity_id source_activity_ids source_window_id
            source_window_match_status status_transition symbol_lock timeline_id
            transition_category transition_reason transition_type trust_boundary
          ),
          bind: [
            station:
              {:first, [{:fun, &BranchEventNormalizer.ground_station_id/1}, {:const, "default"}]}
          ],
          fields: %{
            "ends_at_s" => {:first, [{:copy, "ends_at_s"}, {:copy, "source_ends_at_s"}]},
            "ground_station_id" => {:fun, &BranchEventNormalizer.ground_station_id/1},
            "reason" =>
              {:text,
               [
                 "station ",
                 {:bound, :station},
                 " contact success feedback factor ",
                 {:copy, "contact_success_factor"},
                 " reduces generated contact confidence"
               ]},
            "severity" => {:const, "medium"},
            "starts_at_s" => {:first, [{:copy, "starts_at_s"}, {:copy, "source_starts_at_s"}]},
            "type" => {:const, "contact_success_rate_low"},
            "value" => {:copy, "contact_success_factor"}
          }
        }
      ],
      "degraded_spacecraft" => {:fun, &Hooks.degraded_spacecraft/1},
      "delayed_maneuver" => [
        %{
          fields: %{
            "reason" =>
              {:text, ["maneuver ", {:copy, "activity_id"}, " affects downstream windows"]},
            "severity" => {:const, "high"},
            "type" => {:copy, "type"}
          }
        }
      ],
      "downlink_completion_gap" => [
        %{
          copy: ~w(
            actual_downlink_completion_ratio actual_downlink_requirement_status
            actual_downlink_shortfall_mb actual_throughput_mb allocation_reason
            allocation_status approval_status branch_id scheduler_handoff_status
            capacity_pack_capacity_fraction capacity_pack_contact_ids_by_direction
            capacity_pack_deferred_contact_ids_by_direction
            capacity_pack_deferred_required_capacity_fraction_by_direction
            capacity_pack_group_id capacity_pack_required_capacity_fraction_by_direction
            capacity_pack_selected_contact_ids_by_direction
            capacity_pack_selected_required_capacity_fraction_by_direction
            capacity_pack_status capacity_pack_unused_fraction capacity_pack_used_fraction
            collection_id collection_ids contact_filter_status contact_id
            contact_intent_gate_status contact_result contention_contact_ids
            contention_group_id contention_resource_scope derivation_reasons direction
            downlink_completion_sources downlink_demand_sources downlink_requirement_status
            effective_allocation_status ends_at_s feedback_scope feedback_source
            instrument_id instrument_ids invalid_activity_input
            invalid_activity_input_reason invalid_scheduler_handoff
            invalid_scheduler_handoff_reason latency_objective latitude_deg
            link_capacity_status longitude_deg max_latency_s minimum_elevation_deg
            missed_downlink_activity_id missed_downlink_activity_ids objective_id
            objective_status objective_type operator_action_reason payload_id payload_ids
            planned_contacts planned_downlink_mb planned_latency_s planned_observations
            policy_bundle_id policy_classification priority product_id product_ids
            projected_resource_status realized_status required_capacity_fraction
            required_capacity_fraction_source required_contacts required_downlink_mb
            required_observations required_operator_action
            resolution_priority_override_contact_ids resolution_priority_override_count
            resolution_selection_rule resource_projection_status review_status scenario_id
            score score_delta_from_selected score_term_key score_term_value score_terms
            selected_capacity_adjusted_throughput_mb selected_contact_id
            selected_downlink_shortfall_mb selected_priority_source selection_reason
            source_activity_id source_activity_ids source_objective_status
            source_station_reservation_hold_import_readiness_summary source_window_id
            source_window_ids spacecraft_id starts_at_s station_availability
            station_calendar_directions station_calendar_entry_id
            station_calendar_entry_status station_calendar_provider_entry_id
            station_calendar_provider_id station_calendar_status
            station_calendar_trust_boundary_status station_contention_status
            station_reservation_expiration_status station_reservation_expiration_statuses
            station_reservation_expires_at_s station_reservation_hold_scheduler_write
            station_reservation_hold_contact_ids_by_direction
            station_reservation_hold_contact_ids_by_direction_and_ground_station_id
            station_reservation_hold_contact_ids_by_expiration_status
            station_reservation_hold_contact_ids_by_import_status
            station_reservation_hold_count station_reservation_hold_expiration_status
            station_reservation_hold_expiration_statuses station_reservation_hold_ids
            station_reservation_hold_ids_by_direction
            station_reservation_hold_ids_by_direction_and_ground_station_id
            station_reservation_hold_ids_by_import_status
            station_reservation_hold_ids_by_required_import_action
            station_reservation_hold_import_classification
            station_reservation_hold_import_execution_boundary
            station_reservation_hold_import_readiness_source
            station_reservation_hold_import_readiness_source_artifact_type
            station_reservation_hold_import_readiness_status
            station_reservation_hold_import_readiness_summary_model
            station_reservation_hold_import_status
            station_reservation_hold_import_status_counts
            station_reservation_hold_provider_write
            station_reservation_hold_required_import_action_counts
            station_reservation_hold_reservation_acceptance station_reservation_id
            station_reservation_match_status station_reservation_status station_reserved_by
            suppressed_reason suppression_status target_id timeline_id timeline_score
            trust_boundary
          ),
          fields: %{
            "ground_station_id" => {:fun, &BranchEventNormalizer.ground_station_id/1},
            "reason" => {:fun, &Hooks.downlink_completion_gap_reason/1},
            "severity" => {:const, "medium"},
            "type" => {:const, "downlink_completion_gap"}
          }
        }
      ],
      "downlink_demand_feedback" => [
        %{
          bind: [
            station:
              {:first, [{:fun, &BranchEventNormalizer.ground_station_id/1}, {:const, "default"}]}
          ],
          fields: %{
            "ground_station_id" => {:fun, &BranchEventNormalizer.ground_station_id/1},
            "reason" =>
              {:text,
               [
                 "station ",
                 {:bound, :station},
                 " downlink demand ",
                 {:copy, "required_downlink_mb"},
                 " MB changes generated contact value"
               ]},
            "severity" => {:const, "medium"},
            "type" => {:const, "downlink_demand_declared"},
            "value" => {:copy, "required_downlink_mb"}
          }
        }
      ],
      "fuel_preservation_mode" => [
        %{
          fields: %{
            "reason" => {:const, "fuel preservation changes branch scoring"},
            "severity" => {:const, "medium"},
            "type" => {:const, "fuel_preservation_mode"}
          }
        }
      ],
      "ground_station_outage" => [
        %{
          copy: ~w(
            station_calendar_directions station_calendar_entry_id
            station_calendar_provider_entry_id station_calendar_provider_id
            station_calendar_status station_calendar_trust_boundary_status
          ),
          fields: %{
            "ground_station_id" => {:fun, &BranchEventNormalizer.ground_station_id/1},
            "reason" =>
              {:text,
               [
                 "station ",
                 {:fun, &BranchEventNormalizer.ground_station_id/1},
                 " unavailable during branch window"
               ]},
            "severity" => {:const, "high"},
            "station_availability" => {:const, "unavailable"},
            "type" => {:const, "ground_station_outage"}
          }
        }
      ],
      "ground_station_reserved" => [
        %{
          copy: ~w(
            capacity_fraction derivation_reasons ends_at_s feedback_scope feedback_source
            provider_calendar_contention_availabilities
            provider_calendar_contention_directions provider_calendar_contention_entry_ids
            provider_calendar_contention_group_id provider_calendar_contention_overlap_pairs
            provider_calendar_contention_provider_entry_ids
            provider_calendar_contention_provider_ids
            provider_calendar_contention_reservation_ids
            provider_calendar_contention_reservation_statuses
            provider_calendar_contention_reserved_by provider_calendar_contention_status
            provider_calendar_contention_trust_boundary_statuses required_operator_action
            source_station_reservation_hold_import_readiness_summary
            source_station_reservation_hold_summary starts_at_s
            station_calendar_ambiguous_entry_count station_calendar_ambiguous_entry_ids
            station_calendar_directions station_calendar_entry_ambiguous
            station_calendar_entry_id station_calendar_overlap_availabilities
            station_calendar_overlap_count station_calendar_overlap_entry_ids
            station_calendar_provider_entry_id station_calendar_provider_id
            station_calendar_reservation_ids station_calendar_reservation_overlap_count
            station_calendar_reservation_statuses station_calendar_reserved_by
            station_calendar_status station_calendar_trust_boundary_status
            station_reservation_expiration_status station_reservation_expires_at_s
            station_reservation_hold_scheduler_write
            station_reservation_hold_contact_ids_by_direction
            station_reservation_hold_contact_ids_by_direction_and_ground_station_id
            station_reservation_hold_contact_ids_by_expiration_status
            station_reservation_hold_contact_ids_by_import_status
            station_reservation_hold_count station_reservation_hold_ids
            station_reservation_hold_ids_by_direction
            station_reservation_hold_ids_by_direction_and_ground_station_id
            station_reservation_hold_ids_by_import_status
            station_reservation_hold_ids_by_required_import_action
            station_reservation_hold_import_classification
            station_reservation_hold_import_execution_boundary
            station_reservation_hold_import_readiness_source
            station_reservation_hold_import_readiness_source_artifact_type
            station_reservation_hold_import_readiness_status
            station_reservation_hold_import_readiness_summary_model
            station_reservation_hold_import_status
            station_reservation_hold_import_status_counts
            station_reservation_hold_provider_write
            station_reservation_hold_required_import_action_counts
            station_reservation_hold_reservation_acceptance
            station_reservation_hold_review_status station_reservation_hold_summary_model
            station_reservation_hold_summary_source
            station_reservation_hold_summary_source_artifact_type trust_boundary
          ),
          fields: %{
            "ground_station_id" => {:fun, &BranchEventNormalizer.ground_station_id/1},
            "reason" =>
              {:text,
               [
                 "station ",
                 {:fun, &BranchEventNormalizer.ground_station_id/1},
                 " reserved during branch window"
               ]},
            "severity" => {:const, "high"},
            "station_availability" => {:const, "reserved"},
            "station_contention_status" => {:const, "reserved_overlap"},
            "station_reservation_id" =>
              {:first, [{:copy, "station_reservation_id"}, {:copy, "reservation_id"}]},
            "station_reservation_match_status" =>
              {:first,
               [{:copy, "station_reservation_match_status"}, {:copy, "reservation_match_status"}]},
            "station_reservation_status" =>
              {:first, [{:copy, "station_reservation_status"}, {:copy, "reservation_status"}]},
            "station_reserved_by" =>
              {:first, [{:copy, "station_reserved_by"}, {:copy, "reserved_by"}]},
            "type" => {:const, "ground_station_reserved"}
          }
        }
      ],
      "maneuver_execution_uncertainty_feedback" => [
        %{
          copy: ~w(
            activity_id changed_fields delta_v_3sigma_km_s delta_v_3sigma_magnitude_km_s
            delta_v_3sigma_magnitude_threshold_km_s derivation_reasons ends_at_s
            execution_uncertainty execution_uncertainty_source execution_uncertainty_status
            feedback_key feedback_scope feedback_source maneuver_id replacement_activity_id
            required_operator_action requires_operator_review scenario_id source_activity_id
            source_activity_ids starts_at_s timeline_id timing_3sigma_s
            timing_3sigma_threshold_s trust_boundary
          ),
          fields: %{
            "reason" =>
              {:cond,
               [
                 {[{:member, "execution_uncertainty_status", "missing"}],
                  {:text,
                   [
                     "maneuver ",
                     {:copy, "activity_id"},
                     " is missing execution uncertainty for branch refresh"
                   ]}}
               ],
               {:text,
                [
                  "maneuver ",
                  {:copy, "activity_id"},
                  " execution uncertainty exceeds branch feedback thresholds"
                ]}},
            "severity" => {:const, "medium"},
            "type" =>
              {:cond,
               [
                 {[{:member, "execution_uncertainty_status", "missing"}],
                  {:const, "maneuver_execution_uncertainty_missing"}}
               ], {:const, "maneuver_execution_uncertainty_high"}}
          }
        }
      ],
      "maneuver_success_feedback" => [
        %{
          copy: ~w(
            activity_id changed_fields derivation_reasons ends_at_s feedback_key
            feedback_scope feedback_source maneuver_result maneuver_success_factor
            realized_status replacement_activity_id required_operator_action
            requires_operator_review scenario_id source_activity_id source_activity_ids
            starts_at_s status_transition timeline_id transition_category transition_reason
            transition_type trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "maneuver ",
                 {:copy, "activity_id"},
                 " success feedback factor ",
                 {:copy, "maneuver_success_factor"},
                 " reduces branch confidence"
               ]},
            "severity" => {:const, "medium"},
            "type" => {:const, "maneuver_success_rate_low"},
            "value" => {:copy, "maneuver_success_factor"}
          }
        }
      ],
      "missed_maneuver" => [
        %{
          fields: %{
            "reason" =>
              {:text, ["maneuver ", {:copy, "activity_id"}, " affects downstream windows"]},
            "severity" => {:const, "high"},
            "type" => {:copy, "type"}
          }
        }
      ],
      "model_acceptance_pressure" => [
        %{
          copy: PressureRiskFields.fields(:validation_refresh),
          fields: %{
            "reason" =>
              {:text,
               [
                 "model acceptance ",
                 {:first, [{:copy, "model_id"}, {:copy, "report_id"}, {:const, "report"}]},
                 " requires review"
               ]},
            "severity" =>
              {:if_any_in,
               [
                 {:copy, "validation_status"},
                 {:copy, "issue_severity"},
                 {:copy, "model_acceptance_status"},
                 {:copy, "model_status"},
                 {:copy, "validation_safety_case_status"},
                 {:copy, "evidence_status"},
                 {:copy, "freshness_status"},
                 {:copy, "state_quality_status"},
                 {:copy, "refresh_budget_status"},
                 {:copy, "candidate_limit_status"},
                 {:copy, "required_operator_action"}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:copy, "type"}
          }
        }
      ],
      "observation_success_feedback" => [
        %{
          copy: ~w(
            activity_id allowed_scenario_ids attitude_error_deg attitude_mode_match_status
            attitude_status attitude_target_match_status blur_score branch_id
            candidate_windows changed_fields cloud_cover_fraction collection_id
            collection_ids collection_match_status coverage_objective_id derivation_reasons
            eclipse_overlap_fraction eclipse_overlap_s feedback_key feedback_scope
            feedback_source image_quality_score image_quality_source image_quality_status
            instrument_id instrument_ids instrument_match_status latitude_deg
            lighting_condition_detail lighting_condition_match_status
            lighting_condition_model lighting_confidence lighting_detail_model longitude_deg
            minimum_elevation_deg objective_id objective_status objective_type
            observation_identity_mismatch_fields observation_result
            observation_success_factor payload_id payload_ids payload_match_status
            planned_collection_id planned_instrument_id planned_lighting_condition
            planned_observations planned_payload_id planned_product_id planned_product_ids
            planned_target_id pointing_error_deg pointing_mode_match_status pointing_status
            pointing_target_match_status priority product_ids product_ids_match_status
            product_match_status quality_feedback_source realized_collection_id
            realized_instrument_id realized_lighting_condition realized_payload_id
            realized_product_id realized_product_ids realized_status realized_target_id
            replacement_activity_id required_observations required_operator_action
            requires_operator_review scenario_id source_activity_id source_activity_ids
            source_objective_status spacecraft_constraints spacecraft_id status_transition
            target_id target_match_status timeline_id transition_category transition_reason
            transition_type trust_boundary
          ),
          fields: %{
            "ends_at_s" => {:first, [{:copy, "ends_at_s"}, {:copy, "source_ends_at_s"}]},
            "reason" =>
              {:text,
               [
                 "target ",
                 {:copy, "target_id"},
                 " observation success feedback factor ",
                 {:copy, "observation_success_factor"},
                 " reduces generated observation confidence"
               ]},
            "severity" => {:const, "medium"},
            "starts_at_s" => {:first, [{:copy, "starts_at_s"}, {:copy, "source_starts_at_s"}]},
            "type" => {:const, "observation_success_rate_low"},
            "value" => {:copy, "observation_success_factor"}
          }
        }
      ],
      "operational_readiness_pressure" => [
        %{
          copy: PressureRiskFields.fields(:operational_readiness),
          fields: %{
            "reason" =>
              {:first,
               [
                 {:copy, "readiness_gate_reason"},
                 {:const, "operational readiness pressure requires review before import"}
               ]},
            "severity" =>
              {:if_any_in,
               [
                 {:copy, "readiness_level"},
                 {:copy, "import_classification"},
                 {:copy, "operational_readiness_status"},
                 {:copy, "readiness_gate_status"},
                 {:copy, "readiness_gate_classification"},
                 {:copy, "quality_gate_status"},
                 {:copy, "gate_status"},
                 {:copy, "gate_classification"},
                 {:copy, "required_operator_action"}
               ], RiskSeverity.blocked(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "operational_readiness_pressure"}
          }
        }
      ],
      "provider_counteroffer_pressure" => [
        %{
          copy: PressureRiskFields.fields(:provider_counteroffer),
          fields: %{
            "reason" =>
              {:first,
               [
                 {:copy, "provider_counteroffer_reason"},
                 {:copy, "reason"},
                 {:const, "provider counteroffer requires operator review before schedule import"}
               ]},
            "severity" => {:first, [{:copy, "severity"}, {:const, "medium"}]},
            "type" => {:const, "provider_counteroffer_pressure"}
          }
        }
      ],
      "provider_reservation_request_pressure" => [
        %{
          copy: ~w(
            assumptions contact_id direction ends_at_s feedback_scope feedback_source
            ground_station_id provider_reservation_request_status
            provider_reservation_row_scope required_operator_action source_activity_id
            source_activity_ids source_window_id starts_at_s station_calendar_entry_id
            station_calendar_provider_entry_id station_calendar_provider_id
            station_calendar_reservation_ids station_calendar_reservation_statuses
            station_calendar_reserved_by station_reservation_expiration_status
            station_reservation_expires_at_s station_reservation_id
            station_reservation_match_status station_reservation_status station_reserved_by
            trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "contact ",
                 {:first, [{:copy, "contact_id"}, {:copy, "source_activity_id"}]},
                 " has provider reservation request evidence requiring operator review"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "provider_reservation_request_review"}
          }
        }
      ],
      "quality_gate_pressure" => [
        %{
          copy: PressureRiskFields.fields(:quality_gate),
          fields: %{
            "reason" =>
              {:first,
               [
                 {:copy, "gate_reason"},
                 {:const, "quality gate pressure requires review before import"}
               ]},
            "severity" =>
              {:if_any_in,
               [
                 {:copy, "readiness_level"},
                 {:copy, "import_classification"},
                 {:copy, "operational_readiness_status"},
                 {:copy, "readiness_gate_status"},
                 {:copy, "readiness_gate_classification"},
                 {:copy, "quality_gate_status"},
                 {:copy, "gate_status"},
                 {:copy, "gate_classification"},
                 {:copy, "required_operator_action"}
               ], RiskSeverity.blocked(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "quality_gate_pressure"}
          }
        }
      ],
      "reduced_downlink_capacity" => [
        %{
          fields: %{
            "ground_station_id" => {:fun, &BranchEventNormalizer.ground_station_id/1},
            "reason" =>
              {:text,
               [
                 "downlink capacity reduced to ",
                 {:first, [{:copy, "capacity_fraction"}, {:const, 1.0}]}
               ]},
            "severity" => {:const, "medium"},
            "type" => {:const, "reduced_downlink_capacity"}
          }
        }
      ],
      "refresh_budget_pressure" => [
        %{
          copy: PressureRiskFields.fields(:validation_refresh),
          fields: %{
            "reason" =>
              {:text,
               [
                 "refresh budget ",
                 {:first,
                  [{:copy, "feedback_key"}, {:copy, "candidate_limit_status"}, {:const, "report"}]},
                 " requires review"
               ]},
            "severity" =>
              {:if_any_in,
               [
                 {:copy, "validation_status"},
                 {:copy, "issue_severity"},
                 {:copy, "model_acceptance_status"},
                 {:copy, "model_status"},
                 {:copy, "validation_safety_case_status"},
                 {:copy, "evidence_status"},
                 {:copy, "freshness_status"},
                 {:copy, "state_quality_status"},
                 {:copy, "refresh_budget_status"},
                 {:copy, "candidate_limit_status"},
                 {:copy, "required_operator_action"}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:copy, "type"}
          }
        }
      ],
      "refresh_freshness_pressure" => [
        %{
          copy: PressureRiskFields.fields(:validation_refresh),
          fields: %{
            "reason" =>
              {:text,
               [
                 "refresh freshness ",
                 {:first,
                  [
                    {:copy, "freshness_status"},
                    {:copy, "state_quality_status"},
                    {:const, "report"}
                  ]},
                 " requires review"
               ]},
            "severity" =>
              {:if_any_in,
               [
                 {:copy, "validation_status"},
                 {:copy, "issue_severity"},
                 {:copy, "model_acceptance_status"},
                 {:copy, "model_status"},
                 {:copy, "validation_safety_case_status"},
                 {:copy, "evidence_status"},
                 {:copy, "freshness_status"},
                 {:copy, "state_quality_status"},
                 {:copy, "refresh_budget_status"},
                 {:copy, "candidate_limit_status"},
                 {:copy, "required_operator_action"}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:copy, "type"}
          }
        }
      ],
      "relay_data_path_pressure" => [
        %{
          copy: PressureRiskFields.fields(:relay_data_path),
          fields: %{
            "reason" => {:fun, &Hooks.relay_data_path_reason/1},
            "severity" => {:fun, &Hooks.relay_data_path_severity/1},
            "type" => {:const, "relay_data_path_pressure"}
          }
        }
      ],
      "resource_availability_constraint" => {:fun, &Hooks.resource_availability/1},
      "resource_margin_pressure" => {:fun, &Hooks.resource_margin/1},
      "schema_validation_pressure" => [
        %{
          copy: PressureRiskFields.fields(:validation_refresh),
          fields: %{
            "reason" =>
              {:text,
               [
                 "schema validation ",
                 {:first,
                  [
                    {:copy, "validated_contract"},
                    {:copy, "validated_artifact_family"},
                    {:const, "artifact"}
                  ]},
                 " requires review"
               ]},
            "severity" =>
              {:if_any_in,
               [
                 {:copy, "validation_status"},
                 {:copy, "issue_severity"},
                 {:copy, "model_acceptance_status"},
                 {:copy, "model_status"},
                 {:copy, "validation_safety_case_status"},
                 {:copy, "evidence_status"},
                 {:copy, "freshness_status"},
                 {:copy, "state_quality_status"},
                 {:copy, "refresh_budget_status"},
                 {:copy, "candidate_limit_status"},
                 {:copy, "required_operator_action"}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:copy, "type"}
          }
        }
      ],
      "station_throughput_feedback" => [
        %{
          copy: ~w(
            activity_id actual_throughput_mb changed_fields derivation_reasons
            estimated_throughput_mb feedback_key feedback_scope feedback_source
            replacement_activity_id required_operator_action requires_operator_review
            scenario_id source_activity_id source_activity_ids station_throughput_factor
            status_transition timeline_id transition_category transition_reason
            transition_type trust_boundary
          ),
          bind: [
            station:
              {:first, [{:fun, &BranchEventNormalizer.ground_station_id/1}, {:const, "default"}]}
          ],
          fields: %{
            "ends_at_s" => {:first, [{:copy, "ends_at_s"}, {:copy, "source_ends_at_s"}]},
            "ground_station_id" => {:fun, &BranchEventNormalizer.ground_station_id/1},
            "reason" =>
              {:text,
               [
                 "station ",
                 {:bound, :station},
                 " throughput feedback factor ",
                 {:copy, "station_throughput_factor"},
                 " reduces generated contact capacity"
               ]},
            "severity" => {:const, "medium"},
            "starts_at_s" => {:first, [{:copy, "starts_at_s"}, {:copy, "source_starts_at_s"}]},
            "type" => {:const, "station_throughput_factor_low"},
            "value" => {:copy, "station_throughput_factor"}
          }
        }
      ],
      "target_priority_feedback" => [
        %{
          copy: ~w(
            target_id
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "target ",
                 {:copy, "target_id"},
                 " priority feedback ",
                 {:copy, "priority"},
                 " derives a generated observation branch"
               ]},
            "severity" => {:const, "medium"},
            "type" => {:const, "target_priority_feedback_high"},
            "value" => {:copy, "priority"}
          }
        }
      ],
      "timeline_activity_lifecycle_state_pressure" => [
        %{
          copy: ~w(
            activity_id approval_transition approval_transition_decision assumptions
            derivation_reasons feedback_key feedback_scope feedback_source import_action
            invalid_activity_input invalid_activity_input_count
            invalid_activity_input_reasons operator_action_reasons planned_activity_id
            planned_approval_category planned_approval_status planned_executed
            planned_locked planned_protection_decision planned_status
            planned_status_category planned_timeline_id realized_activity_id
            realized_approval_category realized_approval_status realized_executed
            realized_locked realized_protection_decision realized_status
            realized_status_category realized_timeline_id required_operator_action
            required_operator_actions requires_operator_review review_required
            status_transition status_transition_decision timeline_id transition_decision
            trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "activity ",
                 {:first, [{:copy, "activity_id"}, {:copy, "timeline_id"}]},
                 " carries lifecycle-state review or import pressure"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_activity_lifecycle_state_review"}
          }
        }
      ],
      "timeline_activity_precondition_pressure" => [
        %{
          copy: ~w(
            activity_id activity_type allow_overlap assumptions blocked_precondition_count
            blocked_precondition_types dependency_activity_ids dependency_timeline_ids
            derivation_reasons duplicate_dependency_activity_ids
            duplicate_dependency_timeline_ids duplicate_exclusivity_activity_ids
            duplicate_exclusivity_timeline_ids exclusive_with_activity_ids
            exclusive_with_timeline_ids feedback_key feedback_scope feedback_source
            invalid_activity_input invalid_activity_input_reason precondition_status
            required_operator_action requires_operator_review review_precondition_count
            review_precondition_types timeline_id trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "activity ",
                 {:first, [{:copy, "activity_id"}, {:copy, "timeline_id"}]},
                 " carries blocked, review, dependency, exclusivity, or invalid-input precondition pressure"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_activity_precondition_review"}
          }
        }
      ],
      "timeline_dependency_impact_pressure" => [
        %{
          copy: ~w(
            activity_id dependency_activity_ids dependency_impact_scope
            dependency_impact_status dependency_timeline_ids derivation_reasons
            exclusive_with_activity_ids exclusive_with_timeline_ids feedback_key
            feedback_scope feedback_source impacted_dependency_activity_ids
            impacted_dependency_timeline_ids impacted_exclusive_with_activity_ids
            impacted_exclusive_with_timeline_ids operator_action_reason
            required_operator_action timeline_id trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "activity ",
                 {:first, [{:copy, "activity_id"}, {:copy, "timeline_id"}]},
                 " has dependency or exclusivity links impacted by changed source timeline evidence"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_dependency_impact"}
          }
        }
      ],
      "timeline_integrity_feedback" => [
        %{
          copy: ~w(
            activity_id dependency_cycle_activity_ids dependency_cycle_timeline_ids
            dependency_order_violation_activity_ids dependency_order_violation_timeline_ids
            derivation_reasons exclusivity_violation_activity_ids
            exclusivity_violation_group exclusivity_violation_timeline_ids feedback_key
            feedback_scope feedback_source missing_dependency_activity_ids
            missing_dependency_timeline_ids required_operator_action timeline_id
            timeline_integrity_issue_count timeline_integrity_issue_types
            timeline_integrity_issues timeline_integrity_status trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "activity ",
                 {:first, [{:copy, "activity_id"}, {:copy, "timeline_id"}]},
                 " has dependency or exclusivity integrity issues"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_integrity_issue"}
          }
        }
      ],
      "timeline_lifecycle_state_pressure" => [
        %{
          copy: ~w(
            approval_transition_category_counts assumptions derivation_reasons
            duplicate_timeline_identity_count feedback_key feedback_scope feedback_source
            import_action_counts invalid_activity_input_count invalid_activity_input_ids
            operator_action_reason_counts planned_activity_count
            planned_status_category_counts preserved_count preserved_timeline_ids
            realized_activity_count realized_status_category_counts recordable_count
            recordable_timeline_ids required_operator_action required_operator_action_counts
            requires_operator_review review_activity_ids review_required_count
            review_timeline_ids review_timeline_ids_by_approval_transition_category
            review_timeline_ids_by_operator_action_reason
            review_timeline_ids_by_required_operator_action
            review_timeline_ids_by_status_transition_category row_count
            status_transition_category_counts timeline_lifecycle_state_status
            transition_decision_counts trust_boundary
          ),
          fields: %{
            "reason" =>
              {:const,
               "timeline lifecycle summary carries review, import, duplicate identity, or invalid activity pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_lifecycle_state_review"}
          }
        }
      ],
      "timeline_preservation_pressure" => [
        %{
          copy: ~w(
            activity_count activity_id approval_status approved assumptions
            derivation_reasons feedback_key feedback_scope feedback_source
            invalid_activity_input invalid_activity_input_reason locked
            preservation_sensitive_activity_count preservation_sensitive_activity_ids
            preservation_sensitive_timeline_ids preserve_activity_count
            preserve_activity_ids preserve_timeline_ids protection_category
            protection_decision protection_reason required_operator_action
            requires_operator_review requires_preservation review_change_activity_count
            review_change_activity_ids review_change_timeline_ids status timeline_id
            timeline_preservation_status trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "activity ",
                 {:first, [{:copy, "activity_id"}, {:copy, "timeline_id"}]},
                 " carries lifecycle preservation, review-change, or invalid-input pressure"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_preservation_review"}
          }
        }
      ],
      "timeline_publication_pressure" => [
        %{
          copy: ~w(
            assumptions changed_field_counts changed_fields changed_timeline_ids
            dependency_impact_row_count dependency_impact_status derivation_reasons
            downstream_invalidation_reason_counts downstream_invalidation_reasons
            downstream_invalidation_status downstream_product_ids feedback_key
            feedback_scope feedback_source invalidated_downstream_product_ids
            invalidated_downstream_product_ids_by_reason publication_authority
            publication_id publication_sequence publication_status review_timeline_ids
            source_artifact_id source_artifact_type supersedes_artifact_ids
            timeline_diff_changed_count timeline_diff_review_required_count
            timeline_diff_row_count timeline_ids_by_changed_field trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "timeline publication ",
                 {:first, [{:copy, "publication_id"}, {:copy, "source_artifact_id"}]},
                 " carries review, dependency-impact, changed-field, or downstream invalidation pressure"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_publication_pressure"}
          }
        }
      ],
      "timeline_transition_application_pressure" => [
        %{
          copy: ~w(
            activity_id application_status approval_requirements approval_rule_matches
            approval_status derivation_reasons duplicate_timeline_identity_scope
            feedback_key feedback_scope feedback_source operator_action_reason
            policy_bundle_id policy_classification replacement_duplicate_activity_count
            replacement_duplicate_activity_ids required_operator_action selected_activity
            selected_activity_source source_duplicate_activity_count
            source_duplicate_activity_ids timeline_id timeline_identity_collision
            transition_decision trust_boundary
          ),
          fields: %{
            "reason" =>
              {:text,
               [
                 "timeline transition application ",
                 {:first, [{:copy, "timeline_id"}, {:copy, "activity_id"}]},
                 " carries review, withhold, or duplicate-identity pressure"
               ]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_transition_application_pressure"}
          }
        }
      ],
      "urgent_target" => [
        %{
          copy: ~w(
            feedback_scope feedback_source observation_result realized_status
            source_activity_id source_activity_ids target_id trust_boundary
          ),
          fields: %{
            "reason" => {:text, ["urgent target ", {:copy, "target_id"}, " inserted"]},
            "severity" => {:const, "medium"},
            "type" => {:const, "urgent_target"}
          }
        }
      ],
      "validation_safety_case_pressure" => [
        %{
          copy: PressureRiskFields.fields(:validation_refresh),
          fields: %{
            "reason" =>
              {:text,
               [
                 "validation safety case ",
                 {:first, [{:copy, "evidence_ref"}, {:copy, "report_id"}, {:const, "summary"}]},
                 " requires review"
               ]},
            "severity" =>
              {:if_any_in,
               [
                 {:copy, "validation_status"},
                 {:copy, "issue_severity"},
                 {:copy, "model_acceptance_status"},
                 {:copy, "model_status"},
                 {:copy, "validation_safety_case_status"},
                 {:copy, "evidence_status"},
                 {:copy, "freshness_status"},
                 {:copy, "state_quality_status"},
                 {:copy, "refresh_budget_status"},
                 {:copy, "candidate_limit_status"},
                 {:copy, "required_operator_action"}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:copy, "type"}
          }
        }
      ]
    }
  end
end
