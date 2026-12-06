defmodule OrbitalDynamics.Communications.StationCalendar.ReportSpec.AffectedContacts do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:id, :stable_id, required: true)
  field(:contact_id, :stable_id, required: true)
  field(:scenario_id, :stable_id, required: true)
  field(:ground_station_id, :stable_id, required: true)
  field(:station_calendar_entry_id, :stable_id, required: true)
  field(:status, :string, required: true)

  field(
    :station_availability,
    enum(
      {OrbitalDynamics.Communications.StationCalendar, :capabilities, [], :availability_values}
    ),
    required: true
  )

  field(
    :approval_requirements,
    list_of(nested(OrbitalDynamics.Communications.SpecFragments.ApprovalRequirements))
  )

  field(
    :approval_rule_matches,
    list_of(nested(OrbitalDynamics.Communications.SpecFragments.ApprovalRuleMatches))
  )

  field(
    :approval_status,
    enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])
  )

  field(:capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:command_result, :string)
  field(:command_success, :boolean)
  field(:command_success_factor, :number, min: 0.0, max: 1.0)
  field(:command_success_factor_source, :string)
  field(:contact_result, :string)
  field(:contact_success, :boolean)
  field(:contact_success_factor, :number, min: 0.0, max: 1.0)
  field(:contact_success_factor_source, :string)
  field(:contact_type, :string)
  field(:direction, :string)
  field(:ends_at_s, :number)
  field(:first_resource_pressure_station_calendar_provider_entry_id, :stable_id)
  field(:first_resource_pressure_station_calendar_provider_id, :stable_id)
  field(:operator_action_reason, :string)
  field(:overlap_duration_s, :number)
  field(:overlap_ends_at_s, :number)
  field(:overlap_starts_at_s, :number)
  field(:policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision))
  field(:provenance, :map, schema: %{"additionalProperties" => true})
  field(:provider_counteroffer_cost_delta, :number)
  field(:provider_counteroffer_duration_delta_s, :number)
  field(:provider_counteroffer_end_delta_s, :number)
  field(:provider_counteroffer_ends_at_s, :number)
  field(:provider_counteroffer_id, :stable_id)
  field(:provider_counteroffer_lock_deadline_s, :number)

  field(
    :provider_counteroffer_negotiation_state,
    enum(
      {OrbitalDynamics.Communications.StationCalendar, :capabilities, [],
       :provider_counteroffer_negotiation_states}
    )
  )

  field(:provider_counteroffer_reason_code, :string)
  field(:provider_counteroffer_start_delta_s, :number)
  field(:provider_counteroffer_starts_at_s, :number)
  field(:provider_counteroffer_status, :string)
  field(:required_operator_action, :string)

  field(
    :source_station_calendar_entry,
    nested(OrbitalDynamics.Communications.StationCalendar.ReportSpec.SourceStationCalendarEntry)
  )

  field(
    :source_station_calendar_overlaps,
    list_of(
      nested(OrbitalDynamics.Communications.StationCalendar.ReportSpec.SourceStationCalendarEntry)
    )
  )

  field(:starts_at_s, :number)
  field(:station_calendar_ambiguous_entry_count, :integer, min: 0)
  field(:station_calendar_ambiguous_entry_ids, list_of(:stable_id))
  field(:station_calendar_directions, list_of(:string))
  field(:station_calendar_entry_ambiguous, :boolean)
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
  field(:station_calendar_trust_boundary_status, enum(["declared", "missing"]))
  field(:station_contention_status, :string)
  field(:station_reservation_expires_at_s, :number)
  field(:station_reservation_id, :stable_id)
  field(:station_reservation_match_status, :string)
  field(:station_reservation_status, :string)
  field(:station_reserved_by, :string)
  field(:trust_boundary, :string)
end
