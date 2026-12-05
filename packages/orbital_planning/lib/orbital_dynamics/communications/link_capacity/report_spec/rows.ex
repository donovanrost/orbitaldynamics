defmodule OrbitalDynamics.Communications.LinkCapacity.ReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :ground_station_id, :stable_id, required: true
  field :contact_count, :integer, required: true, min: 0
  field :selected_contact_count, :integer, required: true, min: 0
  field :estimated_throughput_mb, :number, required: true
  field :selected_estimated_throughput_mb, :number, required: true
  field :contact_ids, list_of(:string), required: true
  field :selected_contact_ids, list_of(:string), required: true
  field :actual_completion_contact_count, :integer, min: 0
  field :actual_completion_contact_ids, list_of(:stable_id)

  field :actual_data_rate_throughput_derivations, list_of(:object) do
    field :actual_data_rate_mb_s, :number
    field :actual_data_rate_mbps, :number
    field :actual_throughput_mb, :number
    field :derivation, :string
    field :duration_s, :number
    field :rate_unit, :string
  end

  field :actual_downlink_completion_ratio, :number, min: 0, max: 1
  field :actual_throughput_contact_count, :integer, min: 0
  field :actual_throughput_contact_ids, list_of(:stable_id)
  field :actual_throughput_mb, :number
  field :ambiguous_actual_completion_contact_count, :integer, min: 0
  field :ambiguous_actual_completion_contact_ids, list_of(:stable_id)
  field :ambiguous_actual_throughput_contact_count, :integer, min: 0
  field :ambiguous_actual_throughput_contact_ids, list_of(:stable_id)
  field :ambiguous_selected_contact_id_count, :integer, min: 0
  field :ambiguous_selected_contact_ids, list_of(:stable_id)
  field :capacity_adjusted_throughput_mb, :number
  field :capacity_fraction_max, :number, min: 0.0, max: 1.0
  field :capacity_fraction_min, :number, min: 0.0, max: 1.0
  field :downlink_link_budget_contact_ids, list_of(:stable_id)
  field :downlink_link_budget_count, :integer, min: 0
  field :downlink_link_budget_ids, list_of(:stable_id)
  field :duplicate_contact_candidate_count, :integer, min: 0
  field :duplicate_contact_ids, list_of(:stable_id)
  field :effective_contact_count, :integer, min: 0
  field :ignored_contact_count, :integer, min: 0
  field :ignored_contact_ids, list_of(:stable_id)
  field :ignored_contact_reason_counts, map_of(integer(min: 0))
  field :ignored_selected_contact_count, :integer, min: 0
  field :ignored_selected_contact_ids, list_of(:stable_id)
  field :ignored_selected_contact_reason_counts, map_of(integer(min: 0))
  field :policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision)
  field :required_downlink_contact_count, :integer, min: 0
  field :required_downlink_contact_ids, list_of(:string)
  field :selected_capacity_adjusted_throughput_mb, :number
  field :selected_capacity_utilization_fraction, :number, min: 0.0, max: 1.0
  field :selection_utilization_status, :string
  field :station_availability, :string
  field :station_calendar_directions, list_of(:string)
  field :station_calendar_entry_ids, list_of(:stable_id)
  field :station_calendar_provider_entry_ids, list_of(:stable_id)
  field :station_calendar_provider_ids, list_of(:stable_id)
  field :station_reservation_ids, list_of(:stable_id)
  field :station_reservation_match_statuses, list_of(:string)
  field :station_reservation_statuses, list_of(:string)
  field :station_reserved_bys, list_of(:string)
  field :unmatched_actual_completion_contact_count, :integer, min: 0
  field :unmatched_actual_completion_contact_ids, list_of(:stable_id)
  field :unmatched_actual_throughput_contact_count, :integer, min: 0
  field :unmatched_actual_throughput_contact_ids, list_of(:stable_id)
  field :unused_capacity_adjusted_throughput_mb, :number
end
