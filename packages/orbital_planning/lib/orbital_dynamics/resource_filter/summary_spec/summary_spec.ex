defmodule OrbitalDynamics.ResourceFilter.SummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_filter_summary.v1",
    family: "resource_filter_summary",
    version: 1,
    nested_contracts: ["resource_filter_report.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_resource_filter_summary"
  field :source_artifact_type, :string, required: true, const: "resource_filter_report.v1"
  field :input_candidate_count, :integer, required: true, min: 0
  field :kept_candidate_count, :integer, required: true, min: 0
  field :suppressed_candidate_count, :integer, required: true, min: 0
  field :suppression_review_status, enum(["clear", "review_required"]), required: true
  field :suppressed_candidate_ids, list_of(:stable_id), required: true
  field :suppressed_reason_counts, map_of(integer(min: 0)), required: true
  field :suppressed_candidate_ids_by_reason, map_of(list_of(:stable_id)), required: true
  field :resource_blocking_dimension_counts, map_of(integer(min: 0)), required: true

  field :suppressed_candidate_ids_by_resource_blocking_dimension, map_of(list_of(:stable_id)),
    required: true

  field :suppressed_candidate_ids_by_spacecraft_id, map_of(list_of(:stable_id)), required: true
  field :suppressed_candidate_ids_by_scenario_id, map_of(list_of(:stable_id)), required: true
  field :suppressed_resource_source_quality_counts, map_of(integer(min: 0)), required: true

  field :suppressed_candidate_ids_by_resource_source_quality, map_of(list_of(:stable_id)),
    required: true

  field :suppressed_resource_trust_boundary_status_counts, map_of(integer(min: 0)), required: true

  field :suppressed_candidate_ids_by_resource_trust_boundary_status, map_of(list_of(:stable_id)),
    required: true

  field :invalid_candidate_input_count, :integer, required: true, min: 0
  field :invalid_candidate_input_ids, list_of(:stable_id), required: true
  field :invalid_resource_summary_input_count, :integer, required: true, min: 0
  field :invalid_resource_summary_input_ids, list_of(:stable_id), required: true
  field :duplicate_suppressed_candidate_id_count, :integer, required: true, min: 0
  field :duplicate_suppressed_candidate_row_count, :integer, required: true, min: 0

  field :review_rows, list_of(nested(OrbitalDynamics.ResourceFilter.SummarySpec.ReviewRows)),
    required: true

  field :invalid_resource_summary_inputs, :json_term,
    required: true,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :assumptions, :map, required: true

  field :model_limits,
        list_of(
          enum([
            "artifact_level_only",
            "externally_supplied_resource_summary",
            "no_subsystem_simulation",
            "no_resource_time_propagation",
            "no_schedule_mutation"
          ])
        ),
        const: [
          "artifact_level_only",
          "externally_supplied_resource_summary",
          "no_subsystem_simulation",
          "no_resource_time_propagation",
          "no_schedule_mutation"
        ]
end
