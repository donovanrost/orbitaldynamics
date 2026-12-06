defmodule OrbitalDynamics.Communications.StationCalendar.ReservationHoldImportReadinessSummarySpec.ImportReadinessRows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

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

  field(:contact_id, :stable_id)
  field(:ends_at_s, :number)
  field(:ground_station_id, :stable_id)
  field(:id, :stable_id)
  field(:operator_action_reason, :string)
  field(:overlap_duration_s, :number)
  field(:overlap_ends_at_s, :number)
  field(:overlap_starts_at_s, :number)
  field(:policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision))
  field(:required_operator_action, :string)
  field(:reservation_expires_at_s, list_of(:number))
  field(:reservation_ids, list_of(:stable_id))

  field(
    :reservation_review_row_type,
    enum(["affected_contact", "provider_calendar_contention_group"])
  )

  field(:reservation_statuses, list_of(:string))
  field(:reserved_by, list_of(:string))
  field(:starts_at_s, :number)
  field(:station_calendar_ambiguous_entry_count, :integer, min: 0)
  field(:station_calendar_ambiguous_entry_ids, list_of(:stable_id))
  field(:station_calendar_entry_ambiguous, :boolean)
  field(:station_calendar_entry_id, :stable_id)
  field(:station_calendar_provider_entry_id, :stable_id)
  field(:station_calendar_provider_id, :stable_id)
  field(:station_calendar_reservation_expires_at_s, list_of(:number))
  field(:station_calendar_reservation_ids, list_of(:stable_id))
  field(:station_calendar_reservation_overlap_count, :integer, min: 0)
  field(:station_calendar_reservation_statuses, list_of(:string))
  field(:station_calendar_reserved_by, list_of(:string))
  field(:station_contention_status, :string)

  field(
    :station_reservation_expiration_status,
    enum(["missing", "expired", "active", "declared"])
  )

  field(:station_reservation_expires_at_s, :number)
  field(:station_reservation_hold_import_status, enum(["review_required_before_import"]))
  field(:station_reservation_id, :stable_id)
  field(:station_reservation_match_status, :string)
  field(:station_reservation_status, :string)
  field(:station_reserved_by, :string)
end
