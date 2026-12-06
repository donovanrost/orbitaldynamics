defmodule OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.Activities do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
    schema_keywords: [{"anyOf", [%{"required" => ["type"]}, %{"required" => ["activity_type"]}]}]

  field :id, :stable_id, required: true
  field :scenario_id, :stable_id, required: true
  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true
  field :activity_type, :string
  field :actual_data_volume_mb, :number
  field :actual_data_volume_shortfall_mb, :number
  field :actual_volume_mb, :number
  field :bit_error_rate, :number, min: 0.0, max: 1.0
  field :blur_score, :number, min: 0.0, max: 1.0

  field :scheduler_handoff, :object do
    field :external_id, :stable_id, required: true
    field :activity_type, :string, required: true
    field :schema_contract, :string
  end

  field :carrier_lock, :boolean
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :coding_scheme, :string
  field :command_authority_status, :string
  field :command_authorized, :boolean
  field :command_safety_checked, :boolean
  field :command_safety_status, :string
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :command_success_factor_source, :string
  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :contact_success_factor_source, :string
  field :data_rate_mb_s, :number
  field :data_rate_mbps, :number
  field :data_volume_mb, :number
  field :data_volume_shortfall_mb, :number
  field :degraded, :boolean
  field :delivered_data_volume_mb, :number
  field :dependency_activity_ids, list_of(:stable_id)
  field :direction, enum(["downlink", "uplink", "command", "tracking", "health_check"])
  field :downlink_completion_source, :string
  field :downlink_completion_sources, list_of(:string)
  field :downlink_margin, :number, min: 0.0, max: 1.0
  field :downlink_rate_mb_s, :number
  field :downlink_rate_mbps, :number
  field :downlink_requirement_status, :string
  field :duration_s, :number
  field :eb_no_db, :number
  field :estimated_data_volume_mb, :number
  field :estimated_downlink_mb, :number
  field :estimated_storage_mb, :number
  field :exclusive_with_timeline_ids, list_of(:stable_id)

  field :execution_uncertainty, :object do
    field :delta_v_3sigma_km_s, vector(3)
    field :delta_v_3sigma_magnitude_km_s, :number
    field :model, :string
    field :source, :string
    field :timing_3sigma_s, :number
  end

  field :frame_loss_rate, :number, min: 0.0, max: 1.0
  field :frequency_band, :string
  field :fuel_margin, :number, min: 0.0, max: 1.0
  field :ground_station_id, :stable_id
  field :link_margin_db, :number
  field :link_protocol, :string
  field :link_quality_status, :string
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor_source, :string
  field :min_downlink_mb, :number
  field :missing_data_volume_mb, :number
  field :mode, :string
  field :modulation, :string
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :observation_success_factor_source, :string
  field :packet_loss_rate, :number, min: 0.0, max: 1.0
  field :payload_available, :boolean
  field :planned_data_volume_mb, :number
  field :planned_volume_mb, :number
  field :polarization, :string
  field :power_margin, :number, min: 0.0, max: 1.0
  field :product_ids, list_of(:stable_id)
  field :received_data_volume_mb, :number

  field :repair, :object do
    field :replacement_ranking, :object do
      field :model, :json_term,
        required: true,
        schema: %{"const" => "greedy_repair_replacement_ranking"}

      field :selection_scope, :json_term,
        required: true,
        schema: %{"const" => "viable_unique_candidates_within_repair_intent"}

      field :selected_candidate_id, :stable_id, required: true
      field :evaluated_candidate_count, :integer, required: true, min: 1

      field :rows, list_of(:object), required: true, min: 1 do
        field :rank, :integer, required: true, min: 1
        field :candidate_id, :stable_id, required: true
        field :semantic_candidate_diff_match, :boolean, required: true
        field :candidate_diff_priority, :integer, required: true, schema: %{"enum" => [0, 1]}
        field :candidate_score, :number, required: true
        field :schedule_churn_s, :number, required: true
        field :schedule_churn_penalty, :number, required: true
        field :schedule_move_penalty, :number, required: true
        field :station_calendar_pressure_penalty, :number, required: true
        field :link_capacity_pressure_penalty, :number, required: true
        field :resource_projection_pressure_penalty, :number, required: true
        field :ranking_score, :number, required: true
        field :selected, :boolean, required: true

        field :contact_contention_resolution_group_ids, list_of(:stable_id),
          min: 1,
          schema: %{"uniqueItems" => true}

        field :contact_contention_resolution_pressure_penalty, :number
        field :contact_intent_pressure_penalty, :number

        field :contact_intent_pressure_statuses, list_of(:string),
          min: 1,
          schema: %{
            "items" => %{
              "enum" => [
                "blocked_by_policy",
                "scheduler_handoff_invalid",
                "scheduler_handoff_missing",
                "invalid_activity_input"
              ],
              "type" => "string"
            },
            "uniqueItems" => true
          }

        field :link_capacity_pressure_required_downlink_mb, :number, min: 0
        field :link_capacity_pressure_selected_capacity_adjusted_throughput_mb, :number, min: 0
        field :link_capacity_pressure_shortfall_mb, :number, schema: %{"exclusiveMinimum" => 0}

        field :resource_projection_pressure_risk_indicators, list_of(:object), min: 1 do
          field :type, :string, required: true
          field :severity, :string, required: true
          field :reason, :string, required: true
          field :spacecraft_id, :stable_id, required: true
          field :candidate_id, :stable_id
          field :resource_pressure_types, list_of(:string)
        end

        field :station_calendar_pressure_sources, list_of(:string),
          min: 1,
          schema: %{
            "items" => %{
              "enum" => [
                "campaign_repair.source_contact_allocation_report.rows",
                "campaign_repair.source_station_calendar_report.affected_contacts"
              ],
              "type" => "string"
            },
            "uniqueItems" => true
          }
      end

      field :global_optimization, :json_term, required: true, schema: %{"const" => false}
    end
  end

  field :required_authority, :string
  field :required_data_volume_gap_mb, :number
  field :required_data_volume_mb, :number
  field :required_downlink_mb, :number
  field :required_volume_mb, :number
  field :resource_blocking_dimension, :string
  field :resource_id, :stable_id
  field :resource_provenance, :map, schema: %{"additionalProperties" => true}
  field :resource_source_quality, :string
  field :resource_trust_boundary, :string
  field :resource_trust_boundary_status, :string
  field :selected_data_volume_mb, :number
  field :selected_data_volume_shortfall_mb, :number
  field :selected_downlink_mb, :number
  field :selected_downlink_shortfall_mb, :number
  field :selected_volume_mb, :number
  field :snr_db, :number
  field :source_window, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.SourceWindow)
  field :source_window_id, :stable_id
  field :spacecraft_available, :boolean
  field :spacecraft_id, :stable_id
  field :storage_margin, :number, min: 0.0, max: 1.0
  field :suppressed_activity_types, list_of(:string)
  field :symbol_lock, :boolean
  field :target_data_volume_mb, :number
  field :target_downlink_mb, :number
  field :target_id, :stable_id
  field :target_volume_mb, :number
  field :thermal_margin_c, :number
  field :timeline_id, :stable_id

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :type, :string
end
