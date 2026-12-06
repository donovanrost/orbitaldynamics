defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.Provenance do
  @moduledoc """
  The provenance stage of the operational readiness family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.TimelinePublicationContext.Provenance,
    as: Context

  @counts ~w(
    import_eligible_count import_ineligible_count handoff_only_count execution_allowed_count
    execution_denied_count scheduler_write_allowed_count scheduler_write_denied_count
    operator_authority_granted_count operator_authority_denied_count gate_count
    passed_gate_count review_gate_count analysis_gate_count blocked_gate_count
    non_passed_gate_count ready_for_import_count manifest_review_required_count
    blocked_import_count missing_import_count invalid_scheduler_handoff_count
    review_required_count current_freshness_count stale_freshness_count
    unknown_freshness_count schema_validation_pass_count schema_validation_fail_count
    schema_validation_error_count schema_validation_warning_count
    schema_validation_remediation_count adapter_trust_boundary_missing_count
    adapter_trust_boundary_untrusted_count resource_availability_pressure_count
  )
  @maps ~w(
    readiness_level_counts import_classification_counts status_counts
    execution_boundary_counts analysis_mode_source_counts analysis_mode_counts
    freshness_status_counts schema_validation_status_counts import_status_counts
    scheduler_handoff_status_counts adapter_boundary_status_counts
    resource_availability_reason_counts station_availability_reason_counts
    resource_blocking_dimension_counts review_type_counts import_action_counts
    source_review_type_counts
  )
  @lists ~w(
    resource_availability_reason_ids station_availability_reason_ids
    unavailable_resource_reason_ids
  )
  # Copied without a default.
  @optional ~w(
    gate_status_counts gate_classification_counts gate_ids_by_status
    gate_ids_by_classification passed_gate_ids review_required_gate_ids
    analysis_only_gate_ids blocked_gate_ids non_passed_gate_ids
  )
  @gate_maps ~w(
    gate_status_counts gate_classification_counts gate_ids_by_status gate_ids_by_classification
  )
  @projected_counts ~w(
    gate_count passed_gate_count review_gate_count analysis_gate_count blocked_gate_count
    ready_for_import_count manifest_review_required_count blocked_import_count
    missing_import_count invalid_scheduler_handoff_count review_required_count
    current_freshness_count stale_freshness_count unknown_freshness_count
    schema_validation_pass_count schema_validation_fail_count schema_validation_error_count
    schema_validation_warning_count schema_validation_remediation_count
    adapter_trust_boundary_declared_count adapter_trust_boundary_missing_count
    adapter_trust_boundary_untrusted_count resource_availability_pressure_count
  )
  @projected_maps ~w(
    readiness_level_counts import_classification_counts status_counts analysis_mode_counts
    freshness_status_counts schema_validation_status_counts import_status_counts
    scheduler_handoff_status_counts adapter_boundary_status_counts
    resource_availability_reason_counts station_availability_reason_counts
    resource_blocking_dimension_counts review_type_counts import_action_counts
    source_review_type_counts
  )
  @resource_maps ~w(
    resource_availability_reason_counts station_availability_reason_counts
    resource_blocking_dimension_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "operational_readiness_report",
      name: "operational_readiness",
      replay: %{
        contract: "operational_readiness_report.v1",
        steps:
          [
            {:copy,
             Enum.map(@counts, &{&1, :integer}) ++
               Enum.map(@maps, &{&1, :map}) ++
               Enum.map(@lists, &{&1, :list}) ++ Enum.map(@optional, &{&1, :value})}
          ] ++ Context.steps(true),
        flags:
          [
            {"branch_local_review_pressure",
             [
               {:positive_sum, ~w(review_gate_count blocked_gate_count review_required_count)},
               {:any_nonempty_map,
                ~w(review_type_counts source_review_type_counts) ++ @gate_maps},
               {:any_nonempty_list,
                ~w(review_required_gate_ids blocked_gate_ids non_passed_gate_ids)},
               {:positive, "non_passed_gate_count"}
             ]},
            {"branch_local_import_pressure",
             [
               {:positive_sum,
                ~w(manifest_review_required_count missing_import_count blocked_import_count
                   invalid_scheduler_handoff_count import_ineligible_count)},
               {:nonempty_map, "import_action_counts"}
             ]},
            {"branch_local_execution_boundary_pressure",
             [
               {:any_nonempty_map, ~w(execution_boundary_counts analysis_mode_source_counts)},
               {:positive_sum,
                ~w(handoff_only_count execution_denied_count scheduler_write_denied_count
                   operator_authority_denied_count)}
             ]},
            {"branch_local_resource_pressure",
             [
               {:positive, "resource_availability_pressure_count"},
               {:any_nonempty_map, @resource_maps},
               {:any_nonempty_list, @lists}
             ]}
          ] ++ Context.flags()
      },
      projection: %{
        prefix: "source_report_operational_readiness_",
        branch: true,
        identity: true,
        flags: ~w(
            branch_local_review_pressure branch_local_import_pressure
            branch_local_execution_boundary_pressure branch_local_resource_pressure
          ) ++ Context.projection_flags(),
        fields:
          Enum.map(@projected_counts, &{&1, :count}) ++
            Enum.map(@projected_maps, &{&1, :merge_count_maps}) ++
            Enum.map(@lists, &{&1, :merge_string_lists})
      },
      also:
        &Context.projected_fields(
          &1,
          "operational_readiness_report",
          "source_report_operational_readiness_"
        )
    }
  end
end
