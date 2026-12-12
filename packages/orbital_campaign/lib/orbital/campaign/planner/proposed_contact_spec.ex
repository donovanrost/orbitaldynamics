defmodule Orbital.Campaign.Planner.ProposedContactSpec do
  @moduledoc false

  # `proposed_contact.v2`: a downlink contact candidate produced by
  # `Orbital.Campaign.Planner.ActivityCandidate` and imported by the scheduler handoffer.

  use Orbital.Artifact.Spec,
    contract: "proposed_contact.v2",
    family: "proposed_contact",
    version: 2,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation,
    only: [expect_field_equals: 6, validate_interval: 3]

  @model_limits ["artifact_level_only", "no_provider_reservation", "no_schedule_mutation"]

  def model_limits, do: @model_limits

  field :id, :stable_id, required: true
  field :type, :string, required: true, const: "downlink"
  field :scenario_id, :stable_id, required: true
  field :ground_station_id, :stable_id, required: true
  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true

  field :direction, enum(["downlink", "uplink", "command", "tracking", "health_check"]),
    required: true

  field :estimated_throughput_mb, :number, required: true

  field :source_window, :object, required: true do
    field :window_policy, :string, enum: ["nominal", "inner"]
    field :nominal_starts_at_s, :number
    field :nominal_ends_at_s, :number
    field :window_margins, :map, schema: %{"additionalProperties" => true}
    field :confidence, :string
    field :duration_s, :number
    field :ends_at_s, :number
    field :event_detector, :string
    field :event_time_tolerance_s, :number
    field :event_timing_policy, :string
    field :ground_station_id, :stable_id
    field :id, :stable_id
    field :max_elevation_deg, :number
    field :max_sample_step_s, :number
    field :minimum_elevation_deg, :number
    field :scenario_id, :stable_id
    field :starts_at_s, :number
    field :target_id, :stable_id
    field :type, :string
  end

  field :scheduler_handoff, :object, required: true do
    field :external_id, :stable_id, required: true
    field :activity_type, :string, required: true
    field :schema_contract, :string, const: "proposed_contact.v2"
  end

  field :model_limits, list_of(enum(@model_limits)),
    const: @model_limits,
    const_message: "must match proposed contact model limits"

  field :station_availability, :string
  field :schedule_conflict_status, :string
  field :source_window_id, :stable_id
  field :timeline_id, :stable_id

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :station_reservation_id, :stable_id
  field :station_contention_status, :string
  field :station_reserved_by, :string
  field :station_reservation_status, :string

  # Interval order and identity echoes: the top-level ids must match the nested objects.
  def semantic_checks(contact, path) do
    source_window_id = get_in(contact, ["source_window", "id"])

    []
    |> validate_interval(path, contact)
    |> expect_field_equals(
      path,
      contact,
      "source_window_id",
      source_window_id,
      "must match source_window.id"
    )
    |> timeline_identity(path, contact)
    |> Enum.reverse()
  end

  defp timeline_identity(issues, path, %{"timeline_identity" => %{} = identity} = contact) do
    issues
    |> expect_field_equals(
      path,
      contact,
      "timeline_id",
      identity["timeline_id"],
      "must match timeline_identity.timeline_id"
    )
    |> expect_field_equals(
      path <> ".timeline_identity",
      identity,
      "activity_id",
      contact["id"],
      "must match top-level contact id"
    )
    |> expect_field_equals(
      path <> ".timeline_identity",
      identity,
      "source_window_id",
      contact["source_window_id"],
      "must match top-level source_window_id"
    )
  end

  defp timeline_identity(issues, _path, _contact), do: issues
end
