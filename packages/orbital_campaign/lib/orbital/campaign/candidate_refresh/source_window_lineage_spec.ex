defmodule Orbital.Campaign.CandidateRefresh.SourceWindowLineageSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "source_window_lineage.v1",
    family: "source_window_lineage",
    version: 1,
    nested_contracts: []

  field :schema_contract, :string, required: true, const: "source_window_lineage.v1"
  field :candidate_activity_id, :stable_id, required: true
  field :source_window_id, :stable_id, required: true
  field :source_window_type, :string, required: true
  field :scenario_id, :stable_id, required: true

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

  # Cross-field checks: source-window type identity and agreement of the embedded
  # source_window with the lineage.
  def semantic_checks(artifact, path),
    do:
      Orbital.Resources.SourceWindowLineage.Checks.validate_source_window_lineage_semantics(
        [],
        path,
        artifact
      )
end
