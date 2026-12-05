defmodule OrbitalDynamics.CandidateRefresh.CandidateDiffRowSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "candidate_diff_row.v1",
    family: "candidate_diff_row",
    version: 1,
    nested_contracts: []

  field :schema_contract, :string, required: true, const: "candidate_diff_row.v1"
  field :id, :stable_id, required: true
  field :type, :string, required: true
  field :scenario_id, :stable_id, required: true

  field :diff_reason,
        enum([
          "present_in_prior_candidate_set",
          "present_in_prior_candidate_set_with_semantic_changes",
          "not_present_in_prior_candidate_set",
          "semantically_similar_prior_candidate_changed",
          "ambiguous_semantic_prior_candidate_match"
        ]),
        required: true

  field :starts_at_s, :number
  field :ends_at_s, :number
  field :target_id, :stable_id
  field :ground_station_id, :stable_id
  field :direction, :string
  field :source_target_id, :stable_id
  field :source_target, :map, schema: %{"additionalProperties" => true}
  field :target_latitude_deg, :number
  field :target_longitude_deg, :number
  field :target_minimum_elevation_deg, :number
  field :target_priority, :number
  field :target_priority_source, :string
  field :target_priority_objective_ids, list_of(:stable_id)
  field :target_priority_objective_type, :string
  field :matched_prior_candidate_id, :stable_id
  field :source_window_id, :stable_id
  field :semantic_change_reasons, list_of(:string)

  field :semantic_change_details, list_of(:object) do
    field :field, :string, required: true
    field :reason, :string, required: true

    field :prior_value, :json_term,
      required: true,
      schema: %{
        "anyOf" => [
          %{"type" => "string"},
          %{"type" => "number"},
          %{"type" => "integer"},
          %{"type" => "boolean"},
          %{"type" => "array"},
          %{"type" => "object"},
          %{"type" => "null"}
        ]
      }

    field :refreshed_value, :json_term,
      required: true,
      schema: %{
        "anyOf" => [
          %{"type" => "string"},
          %{"type" => "number"},
          %{"type" => "integer"},
          %{"type" => "boolean"},
          %{"type" => "array"},
          %{"type" => "object"},
          %{"type" => "null"}
        ]
      }

    field :prior_path, :string
    field :refreshed_path, :string
  end

  field :changed_fields, list_of(:string)
  field :candidate_diff_changed_fields, list_of(:string)
  field :candidate_diff_changed_field_count, :integer, min: 0
  field :target_id, :stable_id
  field :target_ids, list_of(:stable_id)
  field :collection_id, :stable_id
  field :collection_ids, list_of(:stable_id)
  field :product_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :payload_id, :stable_id
  field :payload_ids, list_of(:stable_id)
  field :instrument_id, :stable_id
  field :instrument_ids, list_of(:stable_id)
  field :objective_id, :stable_id
  field :objective_ids, list_of(:stable_id)
  field :objective_type, :string
  field :objective_types, list_of(:string)
  field :objective_status, :string
  field :objective_statuses, list_of(:string)
  field :source_objective_status, :string
  field :source_objective_statuses, list_of(:string)
  field :latency_objective, :boolean
  field :max_latency_s, :number, min: 0
  field :planned_latency_s, :number, min: 0
  field :required_contacts, :number, min: 0
  field :planned_contacts, :number, min: 0
  field :required_downlink_mb, :number, min: 0
  field :planned_downlink_mb, :number, min: 0
  field :contact_result, :string
  field :contact_results, list_of(:string)
  field :realized_status, :string
  field :realized_statuses, list_of(:string)
  field :source_activity_id, :stable_id
  field :source_activity_ids, list_of(:stable_id)
  field :missed_downlink_activity_id, :stable_id
  field :missed_downlink_activity_ids, list_of(:stable_id)
  field :feedback_source, :string
  field :feedback_sources, list_of(:string)
  field :feedback_scope, :string
  field :feedback_scopes, list_of(:string)
  field :trust_boundary, :string
  field :trust_boundaries, list_of(:string)
  field :derivation_reasons, list_of(:string)
  field :collection_latency_objective_ids, list_of(:stable_id)
  field :collection_latency_objective_count, :integer, min: 0
  field :collection_latency_objective_source, :string
  field :collection_latency_objective_types, list_of(:string)
  field :candidate_downlink_mb, :number, min: 0
  field :downlink_completion_ratio, :number, min: 0, max: 1
  field :selected_downlink_shortfall_mb, :number, min: 0
  field :downlink_requirement_status, :string
  field :downlink_completion_source, :string
  field :downlink_completion_sources, list_of(:string)

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.CandidateDiffContracts.validate_row_semantics([], path, artifact)
end
