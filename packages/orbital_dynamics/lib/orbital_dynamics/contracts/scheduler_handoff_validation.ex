defmodule OrbitalDynamics.Contracts.SchedulerHandoffValidation do
  @moduledoc false

  alias OrbitalDynamics.Contracts.SchedulerHandoffManifestContracts
  alias OrbitalDynamics.Contracts.SchedulerHandoffRowCallbacks
  alias OrbitalDynamics.Contracts.SchedulerHandoffRowContracts
  alias OrbitalDynamics.Contracts.SchedulerHandoffRowHandoffCallbacks
  alias OrbitalDynamics.Contracts.SchedulerHandoffSourceReviewRowCallbacks
  alias OrbitalDynamics.Contracts.SchedulerHandoffSourceReviewRowContracts
  alias OrbitalDynamics.Contracts.DecisionSupportValidation
  alias OrbitalDynamics.Contracts.OperatorReviewValidation
  alias Orbital.Governance.Contracts.PolicyValidation
  alias OrbitalDynamics.Contracts.SourceEvidenceValidation
  alias Orbital.Timeline.Contracts.TimelineContextValidation
  alias OrbitalDynamics.Contracts.TimelineSourceValidation

  alias Orbital.Artifact.{PrimitiveValidation, StableIdValidation}

  @scheduler_handoff_manifest "scheduler_handoff_manifest.v2"

  def validate_manifest_artifact(issues, path, manifest) do
    {issues, manifest} =
      Orbital.Artifact.CollectionValidation.sanitize_list_field(
        issues,
        path,
        manifest,
        "rows"
      )

    issues
    |> PrimitiveValidation.require_fields(path, manifest, manifest_required_fields())
    |> validate_manifest_semantics(path, manifest)
  end

  @doc """
  The checks of `scheduler_handoff_manifest.v2` that `HandoffManifest.ManifestSpec` does not derive
  (required fields and the field types are declared by the spec).
  """
  def validate_manifest_semantics(issues, path, manifest) do
    issues
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_scheduler_handoff_manifest_boundary(
      path,
      manifest
    )
    |> validate_manifest(path, manifest)
  end

  def validate_optional_manifest(issues, nil), do: issues

  def validate_optional_manifest(issues, %{} = manifest) do
    validate_manifest_artifact(issues, "$.scheduler_handoff_manifest", manifest)
  end

  def validate_optional_manifest(issues, _manifest) do
    [PrimitiveValidation.error("$.scheduler_handoff_manifest", "must be an object") | issues]
  end

  def validate_manifest(issues, path, manifest) do
    SchedulerHandoffManifestContracts.validate(
      issues,
      path,
      manifest,
      OrbitalDynamics.HandoffManifest.capabilities().supported_sources,
      OrbitalDynamics.HandoffManifest.model_limits(),
      OrbitalDynamics.HandoffManifest.manifest_scalar_count_fields(),
      &validate_row/3,
      &OrbitalDynamics.Contracts.ContactAllocationHandoffContracts.validate_expiration_summary/3,
      &OrbitalDynamics.Contracts.SuppressionHandoffContracts.validate_duplicate_groups/3
    )
  end

  def validate_row(issues, path, row) do
    capability = OrbitalDynamics.HandoffManifest.capability()
    callbacks = row_callbacks()

    issues
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_scheduler_handoff_row_boundary(
      path,
      row
    )
    |> SchedulerHandoffRowContracts.validate_import_station_and_target_fields(
      path,
      row,
      capability,
      callbacks
    )
    |> SchedulerHandoffRowContracts.validate_source_context_fields(path, row, callbacks)
    |> SchedulerHandoffRowContracts.validate_handoff_and_timeline_source_fields(
      path,
      row,
      callbacks
    )
  end

  def validate_source_review_row(issues, path, row) do
    SchedulerHandoffSourceReviewRowContracts.validate(
      issues,
      path,
      row,
      source_review_row_callbacks()
    )
  end

  defp row_callbacks do
    SchedulerHandoffRowCallbacks.build(
      validate_contact_allocation_capacity_pack_group:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_capacity_pack_group/3,
      validate_optional_policy_decision_evidence:
        &PolicyValidation.validate_optional_decision_evidence/3,
      validate_optional_policy_escalation: &PolicyValidation.validate_optional_escalation/4,
      validate_optional_candidate_rejection_source_row:
        &OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_optional_source_row/3,
      validate_optional_branch_comparison_source_row:
        &DecisionSupportValidation.validate_optional_branch_comparison_source_row/3,
      validate_source_evidence_fields: &SourceEvidenceValidation.validate_fields/3,
      validate_freshness_source_status_matches:
        &SourceEvidenceValidation.validate_freshness_status_matches/3,
      validate_schema_validation_source_status_matches:
        &SourceEvidenceValidation.validate_schema_validation_status_matches/3,
      validate_execution_source_status_matches:
        &SourceEvidenceValidation.validate_execution_status_matches/3,
      validate_nested_id_match: &StableIdValidation.validate_nested_id_match/7,
      validate_optional_activity_context:
        &TimelineContextValidation.validate_optional_activity_context/4,
      validate_optional_timeline_link:
        &TimelineContextValidation.validate_optional_timeline_link/4,
      validate_optional_timeline_identity:
        &TimelineContextValidation.validate_optional_timeline_identity/4,
      validate_scheduler_handoff_source_review_row: &validate_source_review_row/3,
      validate_operational_readiness_resource_context:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_operational_readiness_resource_context/3,
      validate_operational_readiness_scheduler_handoff_context:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_operational_readiness_scheduler_handoff_context/3
    )
    |> Keyword.merge(row_handoff_callbacks())
  end

  defp source_review_row_callbacks do
    SchedulerHandoffSourceReviewRowCallbacks.build(
      expect_optional_one_of: &PrimitiveValidation.expect_optional_one_of/5,
      expect_optional_type: &PrimitiveValidation.expect_optional_type/5,
      expect_optional_probability: &PrimitiveValidation.expect_optional_probability/4,
      validate_selected_timeline_integrity_fields:
        &Orbital.Timeline.TransitionApplicationChecks.validate_selected_timeline_integrity_fields/3,
      validate_stable_ids: &StableIdValidation.validate_stable_ids/4,
      expect_optional_number: &PrimitiveValidation.expect_optional_number/4,
      validate_optional_stable_id_list: &StableIdValidation.validate_optional_stable_id_list/4,
      validate_optional_policy_decision_evidence:
        &PolicyValidation.validate_optional_decision_evidence/3,
      validate_optional_policy_escalation: &PolicyValidation.validate_optional_escalation/4,
      validate_optional_candidate_rejection_source_row:
        &OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_optional_source_row/3,
      validate_optional_timeline_dependency_impact_source_row:
        &TimelineSourceValidation.validate_optional_timeline_dependency_impact_source_row/3,
      validate_optional_branch_comparison_source_row:
        &DecisionSupportValidation.validate_optional_branch_comparison_source_row/3,
      validate_source_evidence_fields: &SourceEvidenceValidation.validate_fields/3,
      validate_freshness_source_status_matches:
        &SourceEvidenceValidation.validate_freshness_status_matches/3,
      validate_schema_validation_source_status_matches:
        &SourceEvidenceValidation.validate_schema_validation_status_matches/3,
      validate_execution_source_status_matches:
        &SourceEvidenceValidation.validate_execution_status_matches/3,
      validate_operational_readiness_resource_context:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_operational_readiness_resource_context/3,
      validate_contact_allocation_handoff_fields:
        &OrbitalDynamics.Contracts.ContactAllocationHandoffContracts.validate_allocation_fields/3,
      validate_operator_review_row_links: &OperatorReviewValidation.validate_row_links/3,
      validate_contact_allocation_capacity_pack_group:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_capacity_pack_group/3,
      validate_optional_timeline_link:
        &TimelineContextValidation.validate_optional_timeline_link/4,
      validate_optional_timeline_identity:
        &TimelineContextValidation.validate_optional_timeline_identity/4,
      validate_optional_timeline_protection_summary:
        &TimelineContextValidation.validate_optional_timeline_protection_summary/4,
      validate_optional_timeline_activity_state_source:
        &TimelineSourceValidation.validate_optional_timeline_activity_state_source/3,
      validate_optional_timeline_lifecycle_state_source_row:
        &TimelineSourceValidation.validate_optional_timeline_lifecycle_state_source_row/3,
      validate_optional_timeline_activity_precondition_summary_source:
        &TimelineSourceValidation.validate_optional_timeline_activity_precondition_summary_source/3,
      validate_optional_timeline_preservation_source_row:
        &TimelineSourceValidation.validate_optional_timeline_preservation_source_row/3,
      validate_optional_activity_context:
        &TimelineContextValidation.validate_optional_activity_context/4,
      validate_optional_timeline_diff_summary_source:
        &TimelineSourceValidation.validate_optional_timeline_diff_summary_source/3,
      validate_optional_timeline_transition_application_summary_source:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_summary_source/3,
      validate_optional_timeline_transition_application_row:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_row/3,
      validate_optional_timeline_integrity_source_row:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_integrity_source_row/3,
      error: &PrimitiveValidation.error/2
    )
  end

  defp row_handoff_callbacks do
    SchedulerHandoffRowHandoffCallbacks.build(
      validate_contact_allocation_handoff_fields:
        &OrbitalDynamics.Contracts.ContactAllocationHandoffContracts.validate_allocation_fields/3,
      validate_operator_review_row_links: &OperatorReviewValidation.validate_row_links/3,
      validate_optional_timeline_activity_precondition_summary_source:
        &TimelineSourceValidation.validate_optional_timeline_activity_precondition_summary_source/3,
      validate_optional_timeline_activity_state_source:
        &TimelineSourceValidation.validate_optional_timeline_activity_state_source/3,
      validate_optional_timeline_dependency_impact_source_row:
        &TimelineSourceValidation.validate_optional_timeline_dependency_impact_source_row/3,
      validate_optional_timeline_diff_summary_source:
        &TimelineSourceValidation.validate_optional_timeline_diff_summary_source/3,
      validate_optional_timeline_integrity_source_row:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_integrity_source_row/3,
      validate_optional_timeline_lifecycle_state_source_row:
        &TimelineSourceValidation.validate_optional_timeline_lifecycle_state_source_row/3,
      validate_optional_timeline_preservation_source_row:
        &TimelineSourceValidation.validate_optional_timeline_preservation_source_row/3,
      validate_optional_timeline_protection_summary:
        &TimelineContextValidation.validate_optional_timeline_protection_summary/4,
      validate_optional_timeline_transition_application_row:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_row/3,
      validate_optional_timeline_transition_application_summary_source:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_summary_source/3,
      validate_selected_timeline_integrity_fields:
        &Orbital.Timeline.TransitionApplicationChecks.validate_selected_timeline_integrity_fields/3
    )
  end

  defp manifest_required_fields do
    OrbitalDynamics.HandoffManifest.ManifestSpec.contracts()
    |> Map.fetch!(@scheduler_handoff_manifest)
    |> Map.fetch!("required_fields")
  end
end
