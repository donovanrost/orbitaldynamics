defmodule OrbitalDynamics.ResourceFilter.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_filter_report.v1",
    family: "resource_filter_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "resource_summary_availability_and_margin_filter"
  field :input_candidate_count, :integer, required: true, min: 0
  field :kept_candidate_count, :integer, required: true, min: 0
  field :suppressed_candidate_count, :integer, required: true, min: 0

  field :suppressed_candidates,
        list_of(nested(OrbitalDynamics.ResourceFilter.ReportSpec.SuppressedCandidates)),
        required: true

  field :policy, :map

  field :model_limits,
        list_of(enum({OrbitalDynamics.ResourceFilter, :capabilities, [], :known_limits})),
        const: {:source, {OrbitalDynamics.ResourceFilter, :capabilities, []}, :known_limits},
        const_message: "must match resource filter report model limits"

  field :assumptions, :object do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_schedule_mutation"

    field :operator_authority, :string, required: true, const: "not_granted_by_resource_filter"
    field :resource_state_propagation, :string, required: true, const: "not_performed"

    field :candidate_stable_identity_fields,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_candidate_stable_identity_fields, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_candidate_stable_identity_fields, []}},
          const_message: "must match ResourceFilter candidate stable identity fields"

    field :provider_direction_aliases, map_of(:string),
      const:
        {:source,
         {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
          :resource_filter_provider_direction_aliases, []}},
      const_message: "must match ResourceFilter provider direction aliases"

    field :provider_result_map_value_keys,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_provider_result_map_value_keys, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_provider_result_map_value_keys, []}},
          const_message: "must match ResourceFilter provider result map value keys"

    field :resource_availability_aliases, map_of(list_of(:string)),
      const:
        {:source,
         {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
          :resource_filter_availability_aliases, []}},
      const_message: "must match ResourceFilter resource availability aliases"

    field :resource_availability_false_tokens,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_availability_false_tokens, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_availability_false_tokens, []}},
          const_message: "must match ResourceFilter resource availability false tokens"

    field :resource_availability_true_tokens,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_availability_true_tokens, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_availability_true_tokens, []}},
          const_message: "must match ResourceFilter resource availability true tokens"

    field :resource_degraded_aliases,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_degraded_aliases, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_degraded_aliases, []}},
          const_message: "must match ResourceFilter resource degraded aliases"

    field :resource_filter_policy_fields,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_policy_fields, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_policy_fields, []}},
          const_message: "must match ResourceFilter policy fields"

    field :resource_margin_aliases, map_of(list_of(:string)),
      const:
        {:source,
         {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
          :resource_filter_margin_aliases, []}},
      const_message: "must match ResourceFilter resource margin aliases"

    field :resource_power_margin_source_aliases,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_power_margin_source_aliases, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_power_margin_source_aliases, []}},
          const_message: "must match ResourceFilter resource power margin source aliases"

    field :row_review_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_row_review_statuses, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_row_review_statuses, []}},
          const_message: "must match ResourceFilter row review statuses"

    field :station_calendar_direction_aliases, map_of(:string),
      const:
        {:source,
         {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
          :resource_filter_station_calendar_direction_aliases, []}},
      const_message: "must match ResourceFilter station calendar direction aliases"

    field :station_calendar_id_list_fields,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_station_calendar_id_list_fields, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_station_calendar_id_list_fields, []}},
          const_message: "must match ResourceFilter station calendar ID list fields"

    field :suppression_reasons,
          list_of(
            enum(
              {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
               :resource_filter_suppression_reasons, []}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Contracts.ResourceFilterCapabilityContext,
              :resource_filter_suppression_reasons, []}},
          const_message: "must match ResourceFilter suppression reasons"
  end

  field :input_resource_summary_count, :integer, min: 0
  field :valid_resource_summary_count, :integer, min: 0
  field :invalid_resource_summary_input_count, :integer, min: 0
  field :invalid_resource_summary_input_ids, list_of(:stable_id)
  field :invalid_resource_summary_inputs, list_of(:map)
  field :resource_source_quality_counts, map_of(integer(min: 0))
  field :resource_trust_boundary_status_counts, map_of(integer(min: 0))
  field :suppressed_resource_source_quality_counts, map_of(integer(min: 0))
  field :suppressed_candidate_ids_by_resource_source_quality, map_of(list_of(:stable_id))
  field :suppressed_resource_trust_boundary_status_counts, map_of(integer(min: 0))
  field :suppressed_candidate_ids_by_resource_trust_boundary_status, map_of(list_of(:stable_id))
  field :invalid_candidate_input_count, :integer, min: 0
  field :invalid_candidate_input_ids, list_of(:stable_id)
  field :duplicate_suppressed_candidate_row_count, :integer, min: 0
  field :duplicate_suppressed_candidate_id_count, :integer, min: 0

  # Bridge (SPEC_GUIDE "Bridging"): the cross-field checks still live in the hand-written
  # validator. Primitive field checks are derived above and run first, so this only runs on
  # artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.ResourceValidation.validate_resource_filter_report(
        [],
        path,
        artifact
      )
end
