defmodule OrbitalDynamics.CampaignPlanner.SpecFragments.Events do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :type, :string, required: true
  field :accepted_evidence_count, :integer, min: 0
  field :actual_ends_at_s, :number
  field :actual_starts_at_s, :number
  field :blocked_evidence_count, :integer, min: 0
  field :blur_score, :number, min: 0.0, max: 1.0
  field :branch_id, :stable_id
  field :candidate_diff_changed_field_count, :integer, min: 0
  field :candidate_diff_changed_fields, list_of(:string)
  field :capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_group_id, :stable_id
  field :capacity_pack_status, :string
  field :capacity_pack_unused_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_used_fraction, :number, min: 0.0, max: 1.0
  field :changed_fields, list_of(:string)
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :collection_id, :stable_id
  field :collection_ids, list_of(:stable_id)
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :confidence_weight, :number, min: 0.0
  field :confidence_weight_source, :string
  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :derivation_reason, :string
  field :derivation_reasons, list_of(:string)
  field :downlink_completion_source, :string
  field :downlink_completion_sources, list_of(:string)
  field :downlink_demand_sources, list_of(:string)
  field :ends_at_s, :number
  field :evidence_count, :integer, min: 0
  field :evidence_ref, :string
  field :evidence_refs_by_contract, map_of(list_of(:string))
  field :evidence_refs_by_status, map_of(list_of(:string))
  field :evidence_status, :string
  field :evidence_status_counts, map_of(integer(min: 0))
  field :feedback_sample_weight, :number, min: 0.0
  field :feedback_sample_weight_source, :string
  field :feedback_scope, :string
  field :feedback_source, :string
  field :feedback_weight, :number, min: 0.0
  field :feedback_weight_source, :string
  field :ground_station_id, :stable_id
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_source, :string
  field :image_quality_status, :string
  field :input_contract, :string
  field :input_contracts, list_of(:string)
  field :instrument_id, :stable_id
  field :instrument_ids, list_of(:stable_id)
  field :latency_objective, :boolean
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :max_latency_s, :number, min: 0.0
  field :missed_downlink_activity_id, :stable_id
  field :missed_downlink_activity_ids, list_of(:stable_id)
  field :model_blocked_count, :integer, min: 0
  field :model_ids_by_intended_use, map_of(list_of(:string))
  field :model_ids_by_status, map_of(list_of(:string))
  field :model_ids_by_validation_level, map_of(list_of(:string))
  field :objective_id, :stable_id
  field :objective_type, :string
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :payload_id, :stable_id
  field :payload_ids, list_of(:stable_id)
  field :planned_contacts, :number, min: 0.0
  field :planned_downlink_mb, :number, min: 0.0
  field :planned_latency_s, :number, min: 0.0
  field :planned_observations, :number, min: 0.0
  field :priority, :number, min: 0.0
  field :product_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :provenance, :map, schema: %{"additionalProperties" => true}
  field :provider_counteroffer_cost_delta, :number
  field :provider_counteroffer_duration_delta_s, :number
  field :provider_counteroffer_end_delta_s, :number
  field :provider_counteroffer_ends_at_s, :number
  field :provider_counteroffer_id, :stable_id
  field :provider_counteroffer_lock_deadline_s, :number

  field :provider_counteroffer_negotiation_state, :string,
    schema: %{
      "enum" => ["proposed", "pending", "accepted", "rejected", "expired", "canceled", "unknown"]
    }

  field :provider_counteroffer_reason_code, :string
  field :provider_counteroffer_start_delta_s, :number
  field :provider_counteroffer_starts_at_s, :number
  field :provider_counteroffer_status, :string
  field :quality_gate_blocked_count, :integer, min: 0
  field :quality_gate_review_count, :integer, min: 0
  field :required_capacity_fraction, :number, min: 0.0, max: 1.0
  field :required_capacity_fraction_source, :string
  field :required_contacts, :number, min: 0.0
  field :required_downlink_mb, :number, min: 0.0
  field :required_observations, :number, min: 0
  field :reservation_expires_at_s, :number
  field :reservation_id, :stable_id
  field :reservation_status, :string
  field :reserved_by, :string
  field :review_required_evidence_count, :integer, min: 0
  field :sample_weight, :number, min: 0.0
  field :sample_weight_source, :string
  field :scenario_id, :stable_id
  field :schema_error_count, :integer, min: 0
  field :schema_warning_count, :integer, min: 0
  field :score_term_key, :string
  field :score_term_value, :number
  field :score_terms, map_of(:number)

  field :semantic_change_details, list_of(:object) do
    field :field, :string, required: true
    field :reason, :string, required: true

    field :prior_value, :json_term,
      required: true,
      schema: %{
        "anyOf" => [
          %{"type" => "string"},
          %{"type" => "number"},
          %{"type" => "integer"},
          %{"type" => "boolean"},
          %{"type" => "array"},
          %{"type" => "object"},
          %{"type" => "null"}
        ]
      }

    field :refreshed_value, :json_term,
      required: true,
      schema: %{
        "anyOf" => [
          %{"type" => "string"},
          %{"type" => "number"},
          %{"type" => "integer"},
          %{"type" => "boolean"},
          %{"type" => "array"},
          %{"type" => "object"},
          %{"type" => "null"}
        ]
      }

    field :prior_path, :string
    field :refreshed_path, :string
  end

  field :source_activity_id, :stable_id
  field :source_activity_ids, list_of(:stable_id)
  field :source_branch_id, :stable_id
  field :source_branch_ids, list_of(:stable_id)
  field :source_target, :map, schema: %{"additionalProperties" => true}
  field :source_target_id, :stable_id
  field :source_window_id, :stable_id
  field :source_window_ids, list_of(:stable_id)
  field :spacecraft_id, :stable_id
  field :starts_at_s, :number
  field :station_availability, :string
  field :station_calendar_ambiguous_entry_count, :integer, min: 0
  field :station_calendar_ambiguous_entry_ids, list_of(:stable_id)
  field :station_calendar_directions, list_of(:string)
  field :station_calendar_entry_ambiguous, :boolean
  field :station_calendar_entry_id, :stable_id
  field :station_calendar_overlap_availabilities, list_of(:string)
  field :station_calendar_overlap_count, :integer, min: 0
  field :station_calendar_overlap_entry_ids, list_of(:stable_id)
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_provider_id, :stable_id
  field :station_calendar_reservation_expires_at_s, list_of(:number)
  field :station_calendar_reservation_ids, list_of(:stable_id)
  field :station_calendar_reservation_overlap_count, :integer, min: 0
  field :station_calendar_reservation_statuses, list_of(:string)
  field :station_calendar_reserved_by, list_of(:string)
  field :station_calendar_status, :string
  field :station_calendar_trust_boundary_status, enum(["declared", "missing"])
  field :station_contention_status, :string
  field :station_reservation_expires_at_s, :number
  field :station_reservation_id, :stable_id
  field :station_reservation_match_status, :string
  field :station_reservation_status, :string
  field :station_reserved_by, :string
  field :station_throughput_factor, :number, min: 0.0, max: 1.0
  field :target_id, :stable_id
  field :target_latitude_deg, :number
  field :target_longitude_deg, :number
  field :target_minimum_elevation_deg, :number
  field :target_priority, :number, min: 0.0
  field :target_priority_objective_ids, list_of(:stable_id)
  field :target_priority_objective_type, :string
  field :target_priority_source, :string
  field :timeline_score, :number
  field :trust_boundary, :string
  field :validation_safety_case_status, :string
end
