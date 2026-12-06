defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.RiskIndicators do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :type, :string, required: true
  field :severity, :string, required: true
  field :reason, :string, required: true
  field :collection_id, :stable_id
  field :collection_ids, list_of(:stable_id)
  field :contact_result, :string
  field :contact_results, list_of(:string)
  field :derivation_reasons, list_of(:string)
  field :feedback_scope, :string
  field :feedback_scopes, list_of(:string)
  field :feedback_source, :string
  field :feedback_sources, list_of(:string)
  field :first_resource_pressure_station_calendar_provider_entry_id, :stable_id
  field :first_resource_pressure_station_calendar_provider_id, :stable_id
  field :instrument_id, :stable_id
  field :instrument_ids, list_of(:stable_id)
  field :latency_objective, :boolean
  field :max_latency_s, :number
  field :missed_downlink_activity_id, :stable_id
  field :missed_downlink_activity_ids, list_of(:stable_id)
  field :objective_id, :stable_id
  field :objective_ids, list_of(:stable_id)
  field :objective_status, :string
  field :objective_statuses, list_of(:string)
  field :objective_type, :string
  field :objective_types, list_of(:string)
  field :payload_id, :stable_id
  field :payload_ids, list_of(:stable_id)
  field :planned_contacts, :number
  field :planned_downlink_mb, :number
  field :planned_latency_s, :number
  field :product_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :provider_counteroffer_cost_delta, :number
  field :provider_counteroffer_duration_delta_s, :number
  field :provider_counteroffer_end_delta_s, :number
  field :provider_counteroffer_ends_at_s, :number
  field :provider_counteroffer_id, :stable_id
  field :provider_counteroffer_lock_deadline_s, :number
  field :provider_counteroffer_reason_code, :string
  field :provider_counteroffer_start_delta_s, :number
  field :provider_counteroffer_starts_at_s, :number
  field :provider_counteroffer_status, :string
  field :realized_status, :string
  field :realized_statuses, list_of(:string)
  field :required_contacts, :number
  field :required_downlink_mb, :number
  field :source_activity_id, :stable_id
  field :source_activity_ids, list_of(:stable_id)
  field :source_objective_status, :string
  field :source_objective_statuses, list_of(:string)
  field :source_provider_counteroffer, :map
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_provider_id, :stable_id
  field :station_reservation_expiration_status, :string
  field :target_id, :stable_id
  field :target_ids, list_of(:stable_id)
  field :trust_boundaries, :json_term
  field :trust_boundary, :string
  field :value, :json_term
end
