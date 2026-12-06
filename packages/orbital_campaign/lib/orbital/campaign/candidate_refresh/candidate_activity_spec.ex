defmodule Orbital.Campaign.CandidateRefresh.CandidateActivitySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "candidate_activity.v2",
    family: "candidate_activity",
    version: 2,
    nested_contracts: []

  field :id, :stable_id, required: true
  field :type, :string, required: true
  field :scenario_id, :stable_id, required: true
  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true
  field :duration_s, :number, required: true
  field :score, :number, required: true
  field :score_terms, :map, required: true, schema: %{"additionalProperties" => true}
  field :source_window_id, :stable_id, required: true

  field :source_window,
        nested(Orbital.Campaign.CandidateRefresh.CandidateActivitySpec.SourceWindow),
        required: true

  field :activity_context,
        nested(Orbital.Campaign.CandidateRefresh.CandidateActivitySpec.ActivityContext)

  field :blur_score, :number, min: 0.0, max: 1.0
  field :scheduler_handoff, :map, schema: %{"additionalProperties" => true}
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :collection_id, :stable_id
  field :collection_latency_objective_count, :integer, min: 0
  field :collection_latency_objective_ids, list_of(:stable_id)
  field :collection_latency_objective_source, :string
  field :collection_latency_objective_types, list_of(:string)
  field :direction, enum(["downlink", "uplink", "command", "tracking", "health_check"])
  field :eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_s, :number
  field :estimated_throughput_mb, :number
  field :ground_station_id, :stable_id
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_source, :string
  field :image_quality_status, :string
  field :instrument_id, :stable_id
  field :lighting_condition, :string
  field :lighting_condition_detail, :string
  field :lighting_condition_model, :string
  field :lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]}
  field :lighting_detail_model, :string
  field :max_latency_s, :number, min: 0
  field :observation_objective_count, :integer, min: 0
  field :observation_objective_ids, list_of(:stable_id)
  field :observation_objective_source, :string
  field :observation_objective_types, list_of(:string)
  field :payload_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :required_downlink_mb, :number, min: 0
  field :required_observations, :number, min: 0
  field :schedule_conflict_status, :string
  field :schema_contract, :string, const: "candidate_activity.v2"
  field :source_target, :map, schema: %{"additionalProperties" => true}
  field :source_target_id, :stable_id
  field :spacecraft_id, :stable_id
  field :station_availability, :string
  field :station_calendar_directions, list_of(:string)
  field :station_contention_status, :string
  field :station_reservation_expires_at_s, :number
  field :station_reservation_id, :stable_id
  field :station_reservation_status, :string
  field :station_reserved_by, :string
  field :target_id, :stable_id
  field :target_latitude_deg, :number
  field :target_longitude_deg, :number
  field :target_minimum_elevation_deg, :number
  field :target_priority, :number
  field :target_priority_objective_ids, list_of(:stable_id)
  field :target_priority_objective_type, :string
  field :target_priority_source, :string
  field :throughput_model, :map, schema: %{"additionalProperties" => true}

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      Orbital.Campaign.CandidateRefresh.CandidateActivitySpec.Checks.validate([], path, artifact)
end
