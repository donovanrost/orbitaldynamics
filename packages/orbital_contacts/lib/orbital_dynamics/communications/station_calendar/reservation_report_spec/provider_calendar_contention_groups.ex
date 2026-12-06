defmodule OrbitalDynamics.Communications.StationCalendar.ReservationReportSpec.ProviderCalendarContentionGroups do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:approval_requirements, :list)
  field(:approval_rule_matches, :list)

  field(
    :approval_status,
    enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])
  )

  field(:availabilities, list_of(:string))
  field(:directions, list_of(:string))
  field(:ends_at_s, :number)
  field(:entry_count, :integer, min: 0)
  field(:entry_ids, list_of(:stable_id))
  field(:ground_station_id, :stable_id)
  field(:id, :stable_id)
  field(:operator_action_reason, :string)
  field(:overlap_duration_s, :number)

  field :overlap_pairs, list_of(:object) do
    field(:left_entry_id, :stable_id, required: true)
    field(:right_entry_id, :stable_id, required: true)
    field(:overlap_starts_at_s, :number, required: true)
    field(:overlap_ends_at_s, :number, required: true)
    field(:overlap_duration_s, :number, required: true)
  end

  field(:policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision))
  field(:provider_calendar_contention_status, enum(["provider_calendar_overlap"]))
  field(:provider_entry_ids, list_of(:string))
  field(:provider_ids, list_of(:string))
  field(:required_operator_action, enum(["review_station_provider_contention"]))
  field(:reservation_expires_at_s, list_of(:number))
  field(:reservation_ids, list_of(:string))
  field(:reservation_statuses, list_of(:string))
  field(:reserved_by, list_of(:string))

  field(
    :source_station_calendar_entries,
    list_of(
      nested(
        OrbitalDynamics.Communications.StationCalendar.ReservationReportSpec.SourceStationCalendarEntries
      )
    )
  )

  field(:starts_at_s, :number)
  field(:trust_boundary_statuses, list_of(enum(["declared", "missing"])))
end
