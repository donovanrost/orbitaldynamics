defmodule Orbital.Campaign.CandidateRefresh.CandidateDiffReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "candidate_diff_report.v1",
    family: "candidate_diff_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()

  field :model, :string,
    required: true,
    const: "candidate_id_set_diff_with_semantic_change_reasons"

  field :prior_candidate_count, :integer, required: true, min: 0
  field :refreshed_candidate_count, :integer, required: true, min: 0
  field :retained_candidate_count, :integer, required: true, min: 0
  field :new_candidate_count, :integer, required: true, min: 0
  field :invalidated_candidate_count, :integer, required: true, min: 0

  field :retained_candidates,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateDiffReportSpec.RetainedCandidates)
        ),
        required: true

  field :new_candidates,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateDiffReportSpec.RetainedCandidates)
        ),
        required: true

  field :invalidated_candidates, list_of(:object), required: true do
    field :id, :stable_id, required: true
    field :invalidated_reason, :string, required: true
    field :candidate_diff_changed_field_count, :integer, min: 0
    field :candidate_diff_changed_fields, list_of(:string)
    field :candidate_downlink_mb, :number, min: 0
    field :changed_fields, list_of(:string)
    field :collection_id, :stable_id
    field :collection_ids, list_of(:stable_id)
    field :collection_latency_objective_count, :integer, min: 0
    field :collection_latency_objective_ids, list_of(:stable_id)
    field :collection_latency_objective_source, :string
    field :collection_latency_objective_types, list_of(:string)
    field :contact_result, :string
    field :contact_results, list_of(:string)
    field :derivation_reasons, list_of(:string)
    field :direction, :string
    field :downlink_completion_ratio, :number, min: 0, max: 1
    field :downlink_completion_source, :string
    field :downlink_completion_sources, list_of(:string)
    field :downlink_requirement_status, :string
    field :ends_at_s, :number
    field :feedback_scope, :string
    field :feedback_scopes, list_of(:string)
    field :feedback_source, :string
    field :feedback_sources, list_of(:string)
    field :ground_station_id, :stable_id
    field :instrument_id, :stable_id
    field :instrument_ids, list_of(:stable_id)
    field :latency_objective, :boolean
    field :max_latency_s, :number, min: 0
    field :missed_downlink_activity_id, :stable_id
    field :missed_downlink_activity_ids, list_of(:stable_id)
    field :objective_id, :stable_id
    field :objective_ids, list_of(:stable_id)
    field :objective_status, :string
    field :objective_statuses, list_of(:string)
    field :objective_type, :string
    field :objective_types, list_of(:string)
    field :payload_id, :stable_id
    field :payload_ids, list_of(:stable_id)
    field :planned_contacts, :number
    field :planned_downlink_mb, :number
    field :planned_latency_s, :number, min: 0
    field :product_id, :stable_id
    field :product_ids, list_of(:stable_id)
    field :realized_status, :string
    field :realized_statuses, list_of(:string)
    field :replacement_candidate_id, :stable_id
    field :required_contacts, :number
    field :required_downlink_mb, :number, min: 0
    field :scenario_id, :stable_id
    field :selected_downlink_shortfall_mb, :number, min: 0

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

    field :semantic_change_reasons, list_of(:string)
    field :source_activity_id, :stable_id
    field :source_activity_ids, list_of(:stable_id)
    field :source_objective_status, :string
    field :source_objective_statuses, list_of(:string)
    field :source_target, :map, schema: %{"additionalProperties" => true}
    field :source_target_id, :stable_id
    field :source_window_id, :stable_id
    field :starts_at_s, :number
    field :target_id, :stable_id
    field :target_ids, list_of(:stable_id)
    field :target_latitude_deg, :number
    field :target_longitude_deg, :number
    field :target_minimum_elevation_deg, :number
    field :target_priority, :number
    field :target_priority_objective_ids, list_of(:stable_id)
    field :target_priority_objective_type, :string
    field :target_priority_source, :string
    field :trust_boundaries, list_of(:string)
    field :trust_boundary, :string
    field :type, :string
  end

  field :model_limits,
        list_of(enum({Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []}))

  field :valid_prior_candidate_count, :integer, min: 0
  field :invalid_prior_candidate_input_count, :integer, min: 0
  field :invalid_prior_candidate_input_ids, list_of(:stable_id)

  field :source_window_lineage, list_of(:object) do
    field :candidate_activity_id, :stable_id, required: true
    field :source_window_id, :stable_id, required: true
    field :source_window_type, :string, required: true
    field :scenario_id, :stable_id, required: true
    field :candidate_downlink_mb, :number, min: 0
    field :collection_id, :stable_id
    field :collection_ids, list_of(:stable_id)
    field :collection_latency_objective_count, :integer, min: 0
    field :collection_latency_objective_ids, list_of(:stable_id)
    field :collection_latency_objective_source, :string
    field :collection_latency_objective_types, list_of(:string)
    field :contact_result, :string
    field :contact_results, list_of(:string)
    field :derivation_reasons, list_of(:string)
    field :downlink_completion_ratio, :number, min: 0, max: 1
    field :downlink_completion_source, :string
    field :downlink_completion_sources, list_of(:string)
    field :downlink_requirement_status, :string
    field :feedback_scope, :string
    field :feedback_scopes, list_of(:string)
    field :feedback_source, :string
    field :feedback_sources, list_of(:string)
    field :instrument_id, :stable_id
    field :instrument_ids, list_of(:stable_id)
    field :latency_objective, :boolean
    field :max_latency_s, :number, min: 0
    field :missed_downlink_activity_id, :stable_id
    field :missed_downlink_activity_ids, list_of(:stable_id)
    field :objective_id, :stable_id
    field :objective_ids, list_of(:stable_id)
    field :objective_status, :string
    field :objective_statuses, list_of(:string)
    field :objective_type, :string
    field :objective_types, list_of(:string)
    field :payload_id, :stable_id
    field :payload_ids, list_of(:stable_id)
    field :planned_contacts, :number
    field :planned_downlink_mb, :number
    field :planned_latency_s, :number, min: 0
    field :product_id, :stable_id
    field :product_ids, list_of(:stable_id)
    field :realized_status, :string
    field :realized_statuses, list_of(:string)
    field :required_contacts, :number
    field :required_downlink_mb, :number, min: 0
    field :selected_downlink_shortfall_mb, :number, min: 0
    field :source_activity_id, :stable_id
    field :source_activity_ids, list_of(:stable_id)
    field :source_objective_status, :string
    field :source_objective_statuses, list_of(:string)

    field :source_window, :object do
      field :candidate_downlink_mb, :number, min: 0
      field :collection_id, :stable_id
      field :collection_ids, list_of(:stable_id)
      field :collection_latency_objective_count, :integer, min: 0
      field :collection_latency_objective_ids, list_of(:stable_id)
      field :collection_latency_objective_source, :string
      field :collection_latency_objective_types, list_of(:string)
      field :contact_result, :string
      field :contact_results, list_of(:string)
      field :derivation_reasons, list_of(:string)
      field :downlink_completion_ratio, :number, min: 0, max: 1
      field :downlink_completion_source, :string
      field :downlink_completion_sources, list_of(:string)
      field :downlink_requirement_status, :string
      field :duration_s, :number
      field :ends_at_s, :number
      field :feedback_scope, :string
      field :feedback_scopes, list_of(:string)
      field :feedback_source, :string
      field :feedback_sources, list_of(:string)
      field :id, :stable_id
      field :instrument_id, :stable_id
      field :instrument_ids, list_of(:stable_id)
      field :latency_objective, :boolean
      field :max_latency_s, :number, min: 0
      field :missed_downlink_activity_id, :stable_id
      field :missed_downlink_activity_ids, list_of(:stable_id)
      field :objective_id, :stable_id
      field :objective_ids, list_of(:stable_id)
      field :objective_status, :string
      field :objective_statuses, list_of(:string)
      field :objective_type, :string
      field :objective_types, list_of(:string)
      field :payload_id, :stable_id
      field :payload_ids, list_of(:stable_id)
      field :planned_contacts, :number
      field :planned_downlink_mb, :number
      field :planned_latency_s, :number, min: 0
      field :product_id, :stable_id
      field :product_ids, list_of(:stable_id)
      field :realized_status, :string
      field :realized_statuses, list_of(:string)
      field :required_contacts, :number
      field :required_downlink_mb, :number, min: 0
      field :scenario_id, :stable_id
      field :selected_downlink_shortfall_mb, :number, min: 0
      field :source_activity_id, :stable_id
      field :source_activity_ids, list_of(:stable_id)
      field :source_objective_status, :string
      field :source_objective_statuses, list_of(:string)
      field :starts_at_s, :number
      field :target_id, :stable_id
      field :target_ids, list_of(:stable_id)
      field :trust_boundaries, list_of(:string)
      field :trust_boundary, :string
      field :type, :string
    end

    field :target_id, :stable_id
    field :target_ids, list_of(:stable_id)
    field :trust_boundaries, list_of(:string)
    field :trust_boundary, :string
  end

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      Orbital.Campaign.CandidateRefresh.DiffChecks.validate_report_semantics(
        [],
        path,
        artifact
      )
end
