defmodule OrbitalDynamics.Communications.ContactContention.ResolutionReportSpec.Recommendations do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:group_id, :stable_id, required: true)
  field(:ground_station_id, :stable_id, required: true)
  field(:starts_at_s, :number, required: true)
  field(:ends_at_s, :number, required: true)
  field(:selected_contact_id, :stable_id)
  field(:deferred_contact_ids, list_of(:string), required: true)
  field(:candidate_count, :integer, required: true, min: 0)
  field(:selection_reason, :string, required: true)
  field(:action, :string, required: true)
  field(:review_status, :string, required: true)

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

  field :deferred_contact_priorities, list_of(:object) do
    field(:contact_id, :stable_id)
    field(:priority, :number)
    field(:priority_source, :string)
  end

  field(:direction, :string)
  field(:directions, list_of(:string))
  field(:ground_station_ids, list_of(:stable_id))
  field(:ignored_policy_input, :string)
  field(:ignored_priority_override_contact_ids, list_of(:stable_id))
  field(:ignored_priority_override_count, :integer, min: 0)
  field(:ignored_priority_override_input, :string)
  field(:ignored_priority_override_keys, list_of(:string))
  field(:ignored_tie_breakers, list_of(:string))
  field(:max_concurrent_contacts, :integer, min: 0)
  field(:overlap_contact_pair_count, :integer, min: 0)
  field(:overlap_duration_s, :number)
  field(:policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision))
  field(:policy_warnings, list_of(:string))
  field(:priority_field_evidence_counts, map_of(integer(min: 0)))
  field(:priority_fields_without_numeric_evidence, list_of(:string))
  field(:priority_fields_without_numeric_evidence_count, :integer, min: 0)
  field(:requested_priority_fields, list_of(:string))
  field(:requested_selection_rule, :string)
  field(:resolution_priority_fields, list_of(:string))
  field(:resolution_priority_override_contact_ids, list_of(:stable_id))
  field(:resolution_priority_override_count, :integer, min: 0)
  field(:resolution_selection_rule, :string)
  field(:resolution_tie_breakers, list_of(:string))
  field(:resource_scope, :string)
  field(:selected_priority, :number)
  field(:selected_priority_source, :string)
  field(:selected_scenario_id, :stable_id)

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
