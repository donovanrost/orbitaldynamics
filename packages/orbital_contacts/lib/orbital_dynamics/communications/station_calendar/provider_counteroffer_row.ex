defmodule OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferRow do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  alias OrbitalDynamics.Communications.StationCalendar

  @states {StationCalendar, :capabilities, [], :provider_counteroffer_negotiation_states}
  @actions {StationCalendar, :capabilities, [], :provider_counteroffer_actions}
  @lock_statuses {StationCalendar, :capabilities, [],
                  :provider_counteroffer_lock_deadline_statuses}
  @import_statuses {StationCalendar, :capabilities, [], :provider_counteroffer_import_statuses}

  field(:id, :stable_id, required: true)
  field(:provider_counteroffer_id, :stable_id, required: true)
  field(:provider_counteroffer_status, :string, required: true)
  field(:provider_counteroffer_negotiation_state, enum(@states), required: true)
  field(:reviewable, :boolean, required: true)
  field(:required_operator_action, enum(@actions), required: true)
  field(:source_station_calendar_entry, :map, required: true)
  field(:ends_at_s, :number)
  field(:ground_station_id, :stable_id)
  field(:provider_counteroffer_cost_delta, :number)
  field(:provider_counteroffer_duration_delta_s, :number)
  field(:provider_counteroffer_end_delta_s, :number)
  field(:provider_counteroffer_ends_at_s, :number)
  field(:provider_counteroffer_import_status, enum(@import_statuses))
  field(:provider_counteroffer_lock_deadline_s, :number)
  field(:provider_counteroffer_lock_deadline_status, enum(@lock_statuses))
  field(:provider_counteroffer_reason_code, :string)
  field(:provider_counteroffer_start_delta_s, :number)
  field(:provider_counteroffer_starts_at_s, :number)
  field(:starts_at_s, :number)
  field(:station_availability, :string)
  field(:station_calendar_entry_id, :stable_id)
  field(:station_calendar_provider_entry_id, :stable_id)
  field(:station_calendar_provider_id, :stable_id)
end
