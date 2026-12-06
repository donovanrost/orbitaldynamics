defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceQualityGateReport do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id
  field :analysis_gate_count, :integer, min: 0
  field :blocked_gate_count, :integer, min: 0
  field :blur_score, :number, min: 0.0, max: 1.0
  field :candidate_id, :stable_id
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :collection_id, :stable_id
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :contact_id, :stable_id
  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :contention_group_id, :stable_id
  field :diff_status, enum(["added", "removed", "changed", "unchanged"])
  field :dropped_candidate_ids, list_of(:stable_id)
  field :gate_classification_counts, map_of(integer(min: 0))
  field :gate_count, :integer, min: 0
  field :gate_ids_by_classification, map_of(list_of(:stable_id))
  field :gate_ids_by_status, map_of(list_of(:stable_id))
  field :gate_status_counts, map_of(integer(min: 0))
  field :ground_station_id, :stable_id
  field :id, :stable_id
  field :import_classification, enum(["importable", "review_only", "analysis_only", "blocked"])
  field :instrument_id, :stable_id
  field :kept_candidate_ids, list_of(:stable_id)
  field :maneuver_id, :stable_id
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :net_battery_energy_delta_wh, :number
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :passed_gate_count, :integer, min: 0
  field :payload_id, :stable_id
  field :peak_battery_overuse_wh, :number
  field :planned_blur_score, :number, min: 0.0, max: 1.0
  field :planned_cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :planned_timeline_id, :stable_id
  field :product_id, :stable_id
  field :quality_gate_row_ids_by_classification, map_of(list_of(:stable_id))
  field :quality_gate_row_ids_by_status, map_of(list_of(:stable_id))
  field :readiness_level, enum(["import_eligible", "operator_review", "analysis_only", "blocked"])
  field :realized_blur_score, :number, min: 0.0, max: 1.0
  field :realized_cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :realized_timeline_id, :stable_id
  field :replacement_timeline_id, :stable_id
  field :report_id, :stable_id
  field :resource_id, :stable_id
  field :review_gate_count, :integer, min: 0
  field :rule_id, :stable_id
  field :scenario_id, :stable_id
  field :schema_contract, :string, const: "quality_gate_report.v2"
  field :selected_contact_id, :stable_id
  field :source_artifact_id, :stable_id
  field :source_artifact_type, :string
  field :source_timeline_id, :stable_id
  field :source_window_id, :stable_id
  field :spacecraft_id, :stable_id
  field :station_calendar_entry_id, :stable_id
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_provider_id, :stable_id
  field :station_reservation_id, :stable_id
  field :status, enum(["passed", "review_required", "analysis_only", "blocked"])
  field :target_id, :stable_id
  field :timeline_id, :stable_id
  field :total_battery_energy_consumed_wh, :number
  field :total_battery_energy_generated_wh, :number
end
