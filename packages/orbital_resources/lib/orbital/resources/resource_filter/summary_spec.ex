defmodule Orbital.Resources.ResourceFilter.SummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_filter_summary.v2",
    family: "resource_filter_summary",
    version: 2,
    nested_contracts: ["resource_filter_report.v2"]

  field(:schema_contract, :string, required: true, const: "resource_filter_summary.v2")
  field(:model, :string, required: true, const: "artifact_only_resource_filter_summary")
  field(:source_artifact_type, :string, required: true, const: "resource_filter_report.v2")
  field(:input_candidate_count, :integer, required: true, min: 0)
  field(:kept_candidate_count, :integer, required: true, min: 0)
  field(:suppressed_candidate_count, :integer, required: true, min: 0)
  field(:suppression_review_status, enum(["clear", "review_required"]), required: true)
  field(:suppressed_candidate_ids, list_of(:stable_id), required: true)
  field(:suppressed_reason_counts, map_of(integer(min: 0)), required: true)
  field(:suppressed_candidate_ids_by_reason, map_of(list_of(:stable_id)), required: true)
  field(:resource_blocking_dimension_counts, map_of(integer(min: 0)), required: true)

  field(:suppressed_candidate_ids_by_resource_blocking_dimension, map_of(list_of(:stable_id)),
    required: true
  )

  field(:suppressed_candidate_ids_by_spacecraft_id, map_of(list_of(:stable_id)), required: true)
  field(:suppressed_candidate_ids_by_scenario_id, map_of(list_of(:stable_id)), required: true)
  field(:suppressed_resource_source_quality_counts, map_of(integer(min: 0)), required: true)

  field(:suppressed_candidate_ids_by_resource_source_quality, map_of(list_of(:stable_id)),
    required: true
  )

  field(:suppressed_resource_trust_boundary_status_counts, map_of(integer(min: 0)),
    required: true
  )

  field(:suppressed_candidate_ids_by_resource_trust_boundary_status, map_of(list_of(:stable_id)),
    required: true
  )

  field(:invalid_candidate_input_count, :integer, required: true, min: 0)
  field(:invalid_candidate_input_ids, list_of(:stable_id), required: true)
  field(:invalid_resource_summary_input_count, :integer, required: true, min: 0)
  field(:invalid_resource_summary_input_ids, list_of(:stable_id), required: true)
  field(:duplicate_suppressed_candidate_id_count, :integer, required: true, min: 0)
  field(:duplicate_suppressed_candidate_row_count, :integer, required: true, min: 0)

  field(:review_rows, list_of(nested(Orbital.Resources.ResourceFilter.SummarySpec.ReviewRows)),
    required: true
  )

  field(:invalid_resource_summary_inputs, list_of(:map), required: true)

  field(:assumptions, :map, required: true)

  field(
    :model_limits,
    list_of(enum({Orbital.Resources.ResourceFilter, :capabilities, [], :known_limits})),
    const: {:source, {Orbital.Resources.ResourceFilter, :capabilities, []}, :known_limits},
    const_message: "must match resource filter report model limits"
  )

  # Bridge (SPEC_GUIDE "Bridging"): the cross-field checks still live in the hand-written
  # validator. Primitive field checks are derived above and run first, so this only runs on
  # artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      Orbital.Resources.Contracts.ResourceValidation.validate_resource_filter_summary(
        [],
        path,
        artifact
      )
end
