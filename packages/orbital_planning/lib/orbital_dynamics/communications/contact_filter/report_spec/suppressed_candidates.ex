defmodule OrbitalDynamics.Communications.ContactFilter.ReportSpec.SuppressedCandidates do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :type, :string, required: true
  field :scenario_id, :stable_id, required: true

  field :suppressed_reason,
        enum([
          "activity_type_incompatible_with_resource_summary",
          "activity_type_suppressed_by_resource_summary",
          "ambiguous_resource_summary",
          "antenna_unavailable",
          "downlink_margin_below_policy",
          "fuel_margin_below_policy",
          "ground_station_capacity_zero",
          "ground_station_reserved",
          "ground_station_unavailable",
          "invalid_candidate_input",
          "invalid_contact_input",
          "invalid_resource_summary_input",
          "payload_unavailable",
          "power_margin_below_downlink_policy",
          "power_margin_below_observe_policy",
          "provider_counteroffer_review",
          "spacecraft_degraded_payload_unavailable",
          "spacecraft_unavailable",
          "storage_margin_below_observe_policy",
          "thermal_margin_below_policy"
        ]),
        required: true

  field :capacity_fraction, :number, min: 0.0, max: 1.0
  field :direction, :string
  field :downlink_margin, :number
  field :ends_at_s, :number
  field :fuel_margin, :number
  field :ground_station_id, :stable_id
  field :incompatible_activity_types, list_of(:string)
  field :policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision)
  field :power_margin, :number
  field :resource_blocking_dimension, :string
  field :resource_source_quality, :string
  field :resource_trust_boundary_status, :string
  field :source_resource_summary, :map, schema: %{"additionalProperties" => true}
  field :source_station_calendar_entry, :map, schema: %{"additionalProperties" => true}

  field :source_station_calendar_overlaps, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :source_window_id, :stable_id
  field :spacecraft_id, :stable_id
  field :starts_at_s, :number
  field :station_availability, :string
  field :station_calendar_directions, list_of(:string)
  field :station_calendar_entry_id, :stable_id
  field :station_calendar_precedence_availability, :string
  field :station_calendar_precedence_rank, :integer, min: 0
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_provider_id, :stable_id
  field :station_calendar_reservation_ids, list_of(:stable_id)
  field :station_calendar_reservation_overlap_count, :integer, min: 0
  field :station_calendar_reservation_statuses, list_of(:string)
  field :station_calendar_reserved_by, list_of(:string)
  field :station_calendar_status, :string
  field :station_calendar_trust_boundary_status, :string
  field :station_contention_status, :string
  field :station_reservation_expires_at_s, :number
  field :station_reservation_id, :stable_id
  field :station_reservation_match_status, :string
  field :station_reservation_status, :string
  field :station_reserved_by, :string
  field :storage_margin, :number
  field :suppressed_activity_types, list_of(:string)

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      expect_field_at_least: 5,
      expect_field_equals: 6,
      expect_optional_one_of: 5,
      error: 2
    ]

  alias Orbital.Artifact.CollectionAggregation

  @review_statuses [
    "operator_review_required",
    "review_required",
    "pending_operator_review",
    "ready_for_review"
  ]

  # Evidence the schema does not declare as fields: review status, overlap counts and
  # duplicate-row identity.
  def semantic_checks(candidate, path) do
    []
    |> expect_optional_one_of(path, candidate, "review_status", @review_statuses)
    |> expect_field_at_least(
      path,
      candidate,
      "station_calendar_overlap_count",
      list_count(candidate, "station_calendar_overlap_entry_ids")
    )
    |> expect_field_equals(
      path,
      candidate,
      "station_calendar_ambiguous_entry_count",
      list_count(candidate, "station_calendar_ambiguous_entry_ids"),
      "must equal #{list_count(candidate, "station_calendar_ambiguous_entry_ids")}"
    )
    |> expect_field_at_least(
      path,
      candidate,
      "station_calendar_reservation_overlap_count",
      list_count(candidate, "station_calendar_reservation_overlap_entry_ids")
    )
    |> duplicate_evidence(path, candidate)
    |> Enum.reverse()
  end

  defp duplicate_evidence(issues, path, candidate) do
    if candidate["duplicate_suppressed_candidate_id_collision"] == true and
         not Map.has_key?(candidate, "base_candidate_id") do
      [error(path <> ".base_candidate_id", "is required") | issues]
    else
      issues
    end
  end

  defp list_count(map, field), do: CollectionAggregation.list_count(map, field)
end
