defmodule OrbitalDynamics.Communications.ContactContention.ReportSpec.ConflictGroups do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:id, :stable_id, required: true)
  field(:ground_station_id, :stable_id, required: true)
  field(:contact_count, :integer, required: true, min: 0)
  field(:starts_at_s, :number, required: true)
  field(:ends_at_s, :number, required: true)
  field(:direction, :string, required: true)
  field(:required_operator_action, :string, required: true)
  field(:approval_status, :string, required: true)
  field(:contact_ids, list_of(:string), required: true)
  field(:source_window_ids, list_of(:string), required: true)
  field(:scenario_ids, list_of(:string), required: true)

  field :actual_data_rate_throughput_derivations, list_of(:object) do
    field(:actual_data_rate_mb_s, :number)
    field(:actual_data_rate_mbps, :number)
    field(:actual_throughput_mb, :number)
    field(:derivation, :string)
    field(:duration_s, :number)
    field(:rate_unit, :string)
  end

  field(:actual_throughput_mb, :number)
  field(:capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:capacity_fraction_max, :number, min: 0.0, max: 1.0)
  field(:capacity_fraction_min, :number, min: 0.0, max: 1.0)
  field(:contention_window_s, :number)
  field(:directions, list_of(:string))
  field(:duplicate_contact_candidate_count, :integer, min: 0)
  field(:duplicate_contact_id_count, :integer, min: 0)
  field(:duplicate_contact_ids, list_of(:stable_id))
  field(:ground_station_ids, list_of(:stable_id))
  field(:max_concurrent_contacts, :integer, min: 0)
  field(:operator_action_reason, :string)
  field(:overlap_contact_pair_count, :integer, min: 0)
  field(:overlap_duration_s, :number)
  field(:policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision))
  field(:resource_scope, :string)

  field :source_contact_candidates, list_of(:object) do
    field(:direction, :string)
    field(:ends_at_s, :number)
    field(:ground_station_id, :stable_id)
    field(:id, :stable_id)
    field(:scenario_id, :stable_id)
    field(:score, :number)
    field(:source_window_id, :stable_id)
    field(:spacecraft_id, :stable_id)
    field(:starts_at_s, :number)
    field(:type, :string)
  end

  field(:spacecraft_id, :stable_id)
  field(:spacecraft_ids, list_of(:stable_id))
  field(:station_availability, :string)
  field(:station_calendar_reservation_expires_at_s, list_of(:number))
  field(:station_calendar_status, :string)
  field(:total_contact_duration_s, :number)
end
