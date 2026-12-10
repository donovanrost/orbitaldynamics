defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  alias Orbital.Contacts.ContactPlanning.ContactAllocation

  field(:id, :stable_id, required: true)
  field(:contact_id, :stable_id, required: true)

  field(:allocation_status, enum({ContactAllocation, :capabilities, [], :row_statuses}),
    required: true
  )

  field(
    :effective_allocation_status,
    enum({ContactAllocation, :capabilities, [], :effective_row_statuses}),
    required: true
  )

  field :actual_data_rate_throughput_derivation, :object do
    field(:actual_data_rate_mb_s, :number)
    field(:actual_data_rate_mbps, :number)
    field(:actual_throughput_mb, :number)
    field(:derivation, :string)
    field(:duration_s, :number)
    field(:rate_unit, :string)
  end

  field(:actual_throughput_mb, :number)
  field(:allocation_reason, :string)
  field(:antenna_available, :boolean)

  field(
    :approval_requirements,
    list_of(nested(Orbital.Contacts.SpecFragments.ApprovalRequirements))
  )

  field(
    :approval_rule_matches,
    list_of(nested(Orbital.Contacts.SpecFragments.ApprovalRuleMatches))
  )

  field(
    :approval_status,
    enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])
  )

  field(:battery_capacity_wh, :number)
  field(:battery_energy_generated_wh, :number, min: 0.0)
  field(:battery_energy_used_wh, :number)
  field(:battery_state_of_charge, :number, min: 0.0, max: 1.0)
  field(:candidate_downlink_mb, :number, min: 0.0)
  field(:capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:capacity_pack_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:capacity_pack_group_id, :stable_id)
  field(:capacity_pack_status, :string)
  field(:capacity_pack_used_fraction, :number, min: 0.0, max: 1.0)
  field(:command_result, :string)
  field(:command_success, :boolean)
  field(:command_success_factor, :number, min: 0.0, max: 1.0)
  field(:command_success_factor_source, :string)
  field(:completed_fraction, :number, min: 0.0, max: 1.0)
  field(:contact_result, :string)
  field(:contact_status, :string)
  field(:contact_success, :boolean)
  field(:contact_success_factor, :number, min: 0.0, max: 1.0)
  field(:contact_success_factor_source, :string)
  field(:contention_group_id, :stable_id)
  field(:deferred_contact_ids, list_of(:stable_id))

  field :deferred_contact_priorities, list_of(:object) do
    field(:contact_id, :stable_id)
    field(:priority, :number)
    field(:priority_source, :string)
  end

  field(:degraded, :boolean)
  field(:direction, :string)
  field(:downlink_completion_ratio, :number, min: 0.0, max: 1.0)
  field(:downlink_completion_source, :string)
  field(:downlink_completion_sources, list_of(:string))

  field(:downlink_pass_capacity, nested(Orbital.Link.PassCapacity.Spec))
  field(:downlink_link_budget, nested(Orbital.Link.DownlinkLinkBudget.Spec))

  field(:downlink_link_budget_id, :stable_id)
  field(:downlink_margin, :number)
  field(:downlink_requirement_status, :string)
  field(:ends_at_s, :number)
  field(:fuel_margin, :number)
  field(:ground_station_id, :stable_id)
  field(:ignored_priority_override_contact_ids, list_of(:stable_id))
  field(:ignored_priority_override_count, :integer, min: 0)
  field(:ignored_priority_override_input, :string)
  field(:ignored_priority_override_keys, list_of(:string))
  field(:incompatible_activity_types, list_of(:string))
  field(:mode, :string)
  field(:payload_available, :boolean)

  field(
    :policy_decision,
    nested(Orbital.Contacts.SpecFragments.PolicyDecision)
  )

  field(:power_margin, :number)
  field(:priority_field_evidence_counts, map_of(integer(min: 0)))
  field(:priority_fields_without_numeric_evidence, list_of(:string))
  field(:priority_fields_without_numeric_evidence_count, :integer, min: 0)
  field(:provenance, :map, schema: %{"additionalProperties" => true})
  field(:provider_counteroffer_cost_delta, :number)
  field(:provider_counteroffer_duration_delta_s, :number)
  field(:provider_counteroffer_end_delta_s, :number)
  field(:provider_counteroffer_ends_at_s, :number)
  field(:provider_counteroffer_id, :stable_id)
  field(:provider_counteroffer_lock_deadline_s, :number)

  field(
    :provider_counteroffer_negotiation_state,
    enum(["proposed", "pending", "accepted", "rejected", "expired", "canceled", "unknown"])
  )

  field(:provider_counteroffer_reason_code, :string)
  field(:provider_counteroffer_start_delta_s, :number)
  field(:provider_counteroffer_starts_at_s, :number)
  field(:provider_counteroffer_status, :string)
  field(:requested_priority_fields, list_of(:string))
  field(:required_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:required_capacity_fraction_source, :string)
  field(:required_downlink_mb, :number, min: 0.0)
  field(:resolution_priority_override_contact_ids, list_of(:stable_id))
  field(:resolution_priority_override_count, :integer, min: 0)
  field(:resource_blocking_dimension, :string)
  field(:resource_provenance, :map)
  field(:resource_source_quality, :string)
  field(:resource_trust_boundary, :string)
  field(:resource_trust_boundary_status, :string)
  field(:review_status, :string)
  field(:scenario_id, :stable_id)
  field(:selected, :boolean)
  field(:selected_contact_id, :stable_id)
  field(:selected_downlink_shortfall_mb, :number, min: 0.0)
  field(:selected_priority, :number)
  field(:selected_priority_source, :string)
  field(:source_approval_status, :string)
  field(:source_contact_suppression, :map)

  field(
    :source_contention_recommendation,
    nested(
      Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.SourceContentionRecommendation
    )
  )

  field(:source_resource_summary, :map)
  field(:source_resource_suppression, :map)
  field(:source_station_calendar_contact, :map)
  field(:source_station_calendar_entry, :map)
  field(:source_station_calendar_overlaps, :list)
  field(:source_window_id, :stable_id)
  field(:source_window_revision, :string, min: 1)
  field(:spacecraft_available, :boolean)
  field(:spacecraft_id, :stable_id)
  field(:starts_at_s, :number)
  field(:station_availability, :string)
  field(:station_calendar_ambiguous_entry_count, :integer, min: 0)
  field(:station_calendar_ambiguous_entry_ids, list_of(:stable_id))
  field(:station_calendar_directions, list_of(:string))
  field(:station_calendar_entry_ambiguous, :boolean)
  field(:station_calendar_entry_id, :stable_id)
  field(:station_calendar_overlap_availabilities, list_of(:string))
  field(:station_calendar_overlap_count, :integer, min: 0)
  field(:station_calendar_overlap_entry_ids, list_of(:stable_id))
  field(:station_calendar_precedence_availability, :string)
  field(:station_calendar_precedence_rank, :integer, min: 0)
  field(:station_calendar_provider_entry_id, :stable_id)
  field(:station_calendar_provider_id, :stable_id)
  field(:station_calendar_reservation_expires_at_s, list_of(:number))
  field(:station_calendar_reservation_ids, list_of(:stable_id))
  field(:station_calendar_reservation_overlap_count, :integer, min: 0)
  field(:station_calendar_reservation_statuses, list_of(:string))
  field(:station_calendar_reserved_by, list_of(:string))
  field(:station_calendar_status, :string)
  field(:station_calendar_trust_boundary_status, :string)
  field(:station_contention_status, :string)
  field(:station_reservation_expires_at_s, :number)
  field(:station_reservation_id, :stable_id)
  field(:station_reservation_match_status, :string)
  field(:station_reservation_status, :string)
  field(:station_reserved_by, :string)
  field(:storage_margin, :number)
  field(:suppressed_activity_types, list_of(:string))
  field(:suppressed_reason, :string)
  field(:thermal_margin_c, :number)
  field(:trust_boundary, :string)
  field(:type, :string)
end
