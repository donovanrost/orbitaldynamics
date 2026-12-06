defmodule Orbital.Review.OperatorReview do
  @moduledoc """
  Builds artifact-only operator review packages.

  These packages collect contact-contention recommendations, realized feedback,
  plan-delta reviews, approval requirements, warnings, risk explanations, and strategy
  recommendations into a stable import-oriented surface. They do not approve
  work, reserve provider resources, mutate schedules, or execute commands.
  """

  alias Orbital.Review.OperatorReview.BranchComparison
  alias Orbital.Review.OperatorReview.CandidateDiff
  alias Orbital.Review.OperatorReview.CandidateRejection
  alias Orbital.Review.Families.Support.Capabilities
  alias Orbital.Review.Families.CommandWindow.OperatorPackage, as: CommandWindow
  alias Orbital.Review.OperatorReview.CompositeArtifact
  alias Orbital.Review.OperatorReview.ConstraintObjective
  alias Orbital.Review.OperatorReview.ContactContention
  alias Orbital.Review.Families.ContactIntent.OperatorPackage, as: ContactIntent
  alias Orbital.Review.OperatorReview.ExecutionReport
  alias Orbital.Review.OperatorReview.FilterReview
  alias Orbital.Review.OperatorReview.ManeuverExecutionDelta
  alias Orbital.Review.OperatorReview.ManeuverReview
  alias Orbital.Review.OperatorReview.ModelAcceptance
  alias Orbital.Review.OperatorReview.OperationalReadiness
  alias Orbital.Review.Families.OperationalTimeline.OperatorPackage, as: OperationalTimeline
  alias Orbital.Review.OperatorReview.OptimizationReview
  alias Orbital.Review.OperatorReview.PolicyApproval
  alias Orbital.Review.OperatorReview.ProviderCounteroffer
  alias Orbital.Review.OperatorReview.QualityGate
  alias Orbital.Review.OperatorReview.RealizedActivity
  alias Orbital.Review.OperatorReview.RealizedStateSnapshot
  alias Orbital.Review.OperatorReview.RefreshState
  alias Orbital.Review.Families.ResourceProjection.OperatorPackage, as: ResourceProjection
  alias Orbital.Review.OperatorReview.ResultArtifact
  alias Orbital.Review.OperatorReview.SchemaValidation
  alias Orbital.Review.Families.StationCalendar.OperatorPackage, as: StationCalendar
  alias Orbital.Review.OperatorReview.StationReservation
  alias Orbital.Review.OperatorReview.TimelineDiff
  alias Orbital.Review.OperatorReview.TimelineFeedback
  alias Orbital.Review.OperatorReview.TimelineIntegrity
  alias Orbital.Review.OperatorReview.TimelineLifecycleState
  alias Orbital.Review.OperatorReview.TimelinePrecondition
  alias Orbital.Review.OperatorReview.TimelinePreservation
  alias Orbital.Review.OperatorReview.TimelinePublication
  alias Orbital.Review.OperatorReview.TimelineTransitionApplication
  alias Orbital.Review.OperatorReview.ValidationSafetyCase

  alias Orbital.Review.Families.ReviewRows

  @doc """
  Declares the operator-review package model and known limits.
  """
  def capabilities do
    Capabilities.capabilities()
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline feedback report.
  """
  def from_timeline_feedback_report(%{} = report) do
    TimelineFeedback.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a standalone realized-activity row.
  """
  def from_realized_activity(%{} = activity) do
    RealizedActivity.package(activity)
  end

  @doc """
  Builds an `operator_review_package.v2` from a realized-state snapshot.
  """
  def from_realized_state_snapshot(%{} = snapshot) do
    RealizedStateSnapshot.package(snapshot)
  end

  @doc """
  Builds an `operator_review_package.v2` from a top-level study result artifact.
  """
  def from_result_artifact(%{} = artifact) do
    ResultArtifact.package(artifact)
  end

  @doc """
  Builds an `operator_review_package.v2` from a standalone maneuver execution delta.
  """
  def from_maneuver_execution_delta(%{} = delta) do
    ManeuverExecutionDelta.package(delta)
  end

  @doc """
  Builds an `operator_review_package.v2` from an operational timeline report.
  """
  def from_operational_timeline_report(%{} = report) do
    OperationalTimeline.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a standalone planned-activity row.
  """
  def from_planned_activity(%{} = activity) do
    OperationalTimeline.planned_activity_package(activity)
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline diff report.
  """
  def from_timeline_diff_report(%{} = report) do
    TimelineDiff.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a model-only timeline diff summary.
  """
  def from_timeline_diff_summary(%{} = summary) do
    TimelineDiff.summary_package(summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline dependency-impact summary.
  """
  def from_timeline_dependency_impact_summary(%{} = summary) do
    TimelinePublication.dependency_impact_package(summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline publication summary.
  """
  def from_timeline_publication_summary(%{} = summary) do
    TimelinePublication.publication_package(summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline activity precondition summary.
  """
  def from_timeline_activity_precondition_summary(%{} = summary) do
    TimelinePrecondition.package(summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline lifecycle-state summary.
  """
  def from_timeline_lifecycle_state_summary(%{} = summary) do
    TimelineLifecycleState.summary_package(summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a compact activity-state artifact.
  """
  def from_timeline_activity_state(%{} = state) do
    TimelineLifecycleState.activity_state_package(state)
  end

  @doc """
  Builds an `operator_review_package.v2` from a single activity status-state artifact.
  """
  def from_timeline_activity_status_state(%{} = state) do
    TimelineLifecycleState.activity_status_state_package(state)
  end

  @doc """
  Builds an `operator_review_package.v2` from a single activity approval-state artifact.
  """
  def from_timeline_activity_approval_state(%{} = state) do
    TimelineLifecycleState.activity_approval_state_package(state)
  end

  @doc """
  Builds an `operator_review_package.v2` from a single activity lifecycle-state artifact.
  """
  def from_timeline_activity_lifecycle_state(%{} = state) do
    TimelineLifecycleState.activity_lifecycle_state_package(state)
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline preservation report.
  """
  def from_timeline_preservation_report(%{} = report) do
    TimelinePreservation.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a single timeline preservation status artifact.
  """
  def from_timeline_preservation_status(%{} = status) do
    TimelinePreservation.status_package(status)
  end

  @doc """
  Builds an `operator_review_package.v2` from a model-only timeline integrity report.
  """
  def from_timeline_integrity_report(%{} = report) do
    TimelineIntegrity.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a model-only timeline transition-application summary.
  """
  def from_timeline_transition_application_summary(%{} = summary, opts \\ []) do
    TimelineTransitionApplication.summary_package(summary, opts)
  end

  @doc """
  Builds an `operator_review_package.v2` from a timeline transition application report.
  """
  def from_timeline_transition_application_report(%{} = report, opts \\ []) do
    TimelineTransitionApplication.report_package(report, opts)
  end

  @doc """
  Builds an `operator_review_package.v2` from a command-window report.
  """
  def from_command_window_report(%{} = report) do
    CommandWindow.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a maneuver-review report.
  """
  def from_maneuver_review_report(%{} = report) do
    ManeuverReview.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a standalone maneuver recommendation.
  """
  def from_maneuver_recommendation(%{} = recommendation) do
    ManeuverReview.recommendation_package(recommendation)
  end

  @doc """
  Builds an `operator_review_package.v2` from a station-calendar report.
  """
  def from_station_calendar_report(%{} = report) do
    StationCalendar.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a station-reservation report.
  """
  def from_station_reservation_report(%{} = report) do
    StationReservation.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a link-capacity report.
  """
  def from_link_capacity_report(%{} = report) do
    ReviewRows.package(:link_capacity, :package, report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a contact-allocation report.
  """
  def from_contact_allocation_report(%{} = report) do
    ReviewRows.package(:contact_allocation, :report_package, report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a contact-allocation capacity-pack summary.
  """
  def from_contact_allocation_capacity_pack_summary(%{} = summary) do
    ReviewRows.package(:contact_allocation, :capacity_pack_summary_package, summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a contact-allocation reservation-conflict summary.
  """
  def from_contact_allocation_reservation_conflict_summary(%{} = summary) do
    ReviewRows.package(:contact_allocation, :reservation_conflict_summary_package, summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a standalone contact-intent row.
  """
  def from_contact_intent(%{} = intent) do
    ContactIntent.package(intent)
  end

  @doc """
  Builds an `operator_review_package.v2` from a contact-filter report.
  """
  def from_contact_filter_report(%{} = report) do
    FilterReview.contact_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a candidate-diff report.
  """
  def from_candidate_diff_report(%{} = report) do
    CandidateDiff.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a candidate-rejection report.
  """
  def from_candidate_rejection_report(%{} = report) do
    CandidateRejection.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a provider-counteroffer report.
  """
  def from_provider_counteroffer_report(%{} = report) do
    ProviderCounteroffer.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a standalone invalidated-candidate row.
  """
  def from_invalidated_candidate(%{} = candidate) do
    CandidateDiff.invalidated_candidate_package(candidate)
  end

  @doc """
  Builds an `operator_review_package.v2` from a resource-filter report.
  """
  def from_resource_filter_report(%{} = report) do
    FilterReview.resource_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a freshness report.
  """
  def from_freshness_report(%{} = report) do
    RefreshState.freshness_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a refresh-budget report.
  """
  def from_refresh_budget_report(%{} = report) do
    RefreshState.refresh_budget_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a model-acceptance report.
  """
  def from_model_acceptance_report(%{} = report) do
    ModelAcceptance.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a validation safety-case summary.
  """
  def from_validation_safety_case_summary(%{} = summary) do
    ValidationSafetyCase.package(summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a resource-projection report.
  """
  def from_resource_projection_report(%{} = report) do
    ResourceProjection.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a resource-projection flow summary.
  """
  def from_resource_projection_flow_summary(%{} = summary) do
    ResourceProjection.flow_summary_package(summary)
  end

  @doc """
  Builds an `operator_review_package.v2` from a constraint report.
  """
  def from_constraint_report(%{} = report) do
    ConstraintObjective.constraint_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from an objective-satisfaction report.
  """
  def from_objective_satisfaction_report(%{} = report) do
    ConstraintObjective.objective_satisfaction_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a policy-decision artifact.
  """
  def from_policy_decision(%{} = decision) do
    PolicyApproval.policy_decision_package(decision)
  end

  @doc """
  Builds an `operator_review_package.v2` from a standalone approval requirement.
  """
  def from_approval_requirement(%{} = requirement) do
    PolicyApproval.approval_requirement_package(requirement)
  end

  @doc """
  Builds an `operator_review_package.v2` from a contact-contention report.
  """
  def from_contact_contention_report(%{} = report) do
    ContactContention.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a contact-contention resolution report.
  """
  def from_contact_contention_resolution_report(%{} = report) do
    ContactContention.resolution_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a branch-comparison report.
  """
  def from_branch_comparison_report(%{} = report) do
    BranchComparison.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a ranking comparison report.
  """
  def from_ranking_comparison_report(%{} = report) do
    OptimizationReview.ranking_comparison_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a score-term report.
  """
  def from_score_term_report(%{} = report) do
    OptimizationReview.score_term_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from an objective-tradeoff report.
  """
  def from_objective_tradeoff_report(%{} = report) do
    OptimizationReview.objective_tradeoff_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a Pareto-frontier report.
  """
  def from_pareto_frontier_report(%{} = report) do
    OptimizationReview.pareto_frontier_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a schema-validation report.
  """
  def from_schema_validation_report(%{} = report) do
    SchemaValidation.report_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a schema-validation batch report.
  """
  def from_schema_validation_batch_report(%{} = report) do
    SchemaValidation.batch_package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from an execution report.
  """
  def from_execution_report(%{} = report) do
    ExecutionReport.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from an operational-readiness report.
  """
  def from_operational_readiness_report(%{} = report) do
    OperationalReadiness.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a quality-gate report.
  """
  def from_quality_gate_report(%{} = report) do
    QualityGate.package(report)
  end

  @doc """
  Builds an `operator_review_package.v2` from a V1 campaign artifact.
  """
  def from_campaign_artifact(%{} = artifact) do
    CompositeArtifact.campaign_package(artifact)
  end

  @doc """
  Builds an `operator_review_package.v2` from a candidate refresh artifact.
  """
  def from_candidate_refresh_artifact(%{} = artifact) do
    CompositeArtifact.candidate_refresh_package(artifact)
  end

  @doc """
  Builds an `operator_review_package.v2` from a V2 repair artifact.
  """
  def from_repair_artifact(%{} = artifact) do
    CompositeArtifact.repair_package(artifact)
  end

  @doc """
  Builds an `operator_review_package.v2` from a V3 strategy artifact.
  """
  def from_strategy_artifact(%{} = artifact) do
    CompositeArtifact.strategy_package(artifact)
  end

  @doc """
  Builds an operator review package from any supported source artifact.

  The artifact's `schema_contract` (or, for campaign plans, its
  `schema_version`) selects the matching `from_*` builder. An existing
  `operator_review_package.v2` is returned unchanged.
  """
  def from_artifact(
        %{"schema_contract" => "timeline_transition_application_report.v2"} = artifact,
        opts
      )
      when is_list(opts),
      do: from_timeline_transition_application_report(artifact, opts)

  def from_artifact(
        %{schema_contract: "timeline_transition_application_report.v2"} = artifact,
        opts
      )
      when is_list(opts),
      do: from_timeline_transition_application_report(artifact, opts)

  def from_artifact(%{"schema_contract" => "operator_review_package.v2"} = artifact),
    do: artifact

  def from_artifact(%{"schema_contract" => "candidate_refresh.v2"} = artifact),
    do: from_candidate_refresh_artifact(artifact)

  def from_artifact(%{"schema_contract" => "result_artifact.v2"} = artifact),
    do: from_result_artifact(artifact)

  def from_artifact(%{"schema_contract" => "operational_readiness_report.v2"} = artifact),
    do: from_operational_readiness_report(artifact)

  def from_artifact(%{"schema_contract" => "quality_gate_report.v2"} = artifact),
    do: from_quality_gate_report(artifact)

  def from_artifact(%{"schema_contract" => "model_acceptance_report.v1"} = artifact),
    do: from_model_acceptance_report(artifact)

  def from_artifact(%{"schema_contract" => "validation_safety_case_summary.v2"} = artifact),
    do: from_validation_safety_case_summary(artifact)

  def from_artifact(%{"schema_version" => 2, "run" => %{}, "execution_report" => %{}} = artifact),
    do: from_result_artifact(artifact)

  def from_artifact(%{"schema_contract" => "resource_projection_flow_summary.v2"} = artifact),
    do: from_resource_projection_flow_summary(artifact)

  def from_artifact(%{"schema_version" => 2} = artifact),
    do: from_campaign_artifact(artifact)

  def from_artifact(%{"schema_version" => 3} = artifact),
    do: from_repair_artifact(artifact)

  def from_artifact(%{"schema_version" => 4} = artifact),
    do: from_strategy_artifact(artifact)

  def from_artifact(%{"schema_contract" => "timeline_feedback_report.v2"} = artifact),
    do: from_timeline_feedback_report(artifact)

  def from_artifact(%{"schema_contract" => "realized_activity.v1"} = artifact),
    do: from_realized_activity(artifact)

  def from_artifact(%{"schema_contract" => "realized_state_snapshot.v2"} = artifact),
    do: from_realized_state_snapshot(artifact)

  def from_artifact(%{"schema_contract" => "planned_activity.v2"} = artifact),
    do: from_planned_activity(artifact)

  def from_artifact(%{"schema_contract" => "operational_timeline_report.v2"} = artifact),
    do: from_operational_timeline_report(artifact)

  def from_artifact(%{"schema_contract" => "timeline_diff_report.v2"} = artifact),
    do: from_timeline_diff_report(artifact)

  def from_artifact(%{"schema_contract" => "timeline_diff_summary.v1"} = artifact),
    do: from_timeline_diff_summary(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_diff_summary"} = artifact),
    do: from_timeline_diff_summary(artifact)

  def from_artifact(%{"schema_contract" => "timeline_dependency_impact_summary.v2"} = artifact),
    do: from_timeline_dependency_impact_summary(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_dependency_impact_summary"} = artifact),
    do: from_timeline_dependency_impact_summary(artifact)

  def from_artifact(%{"schema_contract" => "timeline_publication_summary.v2"} = artifact),
    do: from_timeline_publication_summary(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_publication_summary"} = artifact),
    do: from_timeline_publication_summary(artifact)

  def from_artifact(
        %{"schema_contract" => "timeline_activity_precondition_summary.v1"} = artifact
      ),
      do: from_timeline_activity_precondition_summary(artifact)

  def from_artifact(
        %{"model" => "artifact_only_timeline_activity_precondition_summary"} = artifact
      ),
      do: from_timeline_activity_precondition_summary(artifact)

  def from_artifact(%{"schema_contract" => "timeline_lifecycle_state_summary.v1"} = artifact),
    do: from_timeline_lifecycle_state_summary(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_lifecycle_state_summary"} = artifact),
    do: from_timeline_lifecycle_state_summary(artifact)

  def from_artifact(%{"schema_contract" => "timeline_activity_state.v2"} = artifact),
    do: from_timeline_activity_state(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_activity_state"} = artifact),
    do: from_timeline_activity_state(artifact)

  def from_artifact(%{"schema_contract" => "timeline_activity_status_state.v1"} = artifact),
    do: from_timeline_activity_status_state(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_activity_status_state"} = artifact),
    do: from_timeline_activity_status_state(artifact)

  def from_artifact(%{"schema_contract" => "timeline_activity_approval_state.v1"} = artifact),
    do: from_timeline_activity_approval_state(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_activity_approval_state"} = artifact),
    do: from_timeline_activity_approval_state(artifact)

  def from_artifact(%{"schema_contract" => "timeline_activity_lifecycle_state.v2"} = artifact),
    do: from_timeline_activity_lifecycle_state(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_activity_lifecycle_state"} = artifact),
    do: from_timeline_activity_lifecycle_state(artifact)

  def from_artifact(%{"schema_contract" => "timeline_preservation_report.v1"} = artifact),
    do: from_timeline_preservation_report(artifact)

  def from_artifact(%{"model" => "artifact_only_lifecycle_preservation_summary"} = artifact),
    do: from_timeline_preservation_report(artifact)

  def from_artifact(%{"schema_contract" => "timeline_preservation_status.v1"} = artifact),
    do: from_timeline_preservation_status(artifact)

  def from_artifact(%{"model" => "artifact_only_lifecycle_preservation_status"} = artifact),
    do: from_timeline_preservation_status(artifact)

  def from_artifact(%{"schema_contract" => "timeline_integrity_report.v2"} = artifact),
    do: from_timeline_integrity_report(artifact)

  def from_artifact(%{"model" => "artifact_only_timeline_integrity_summary"} = artifact),
    do: from_timeline_integrity_report(artifact)

  def from_artifact(
        %{"schema_contract" => "timeline_transition_application_summary.v2"} = artifact
      ),
      do: from_timeline_transition_application_summary(artifact)

  def from_artifact(
        %{"model" => "artifact_only_timeline_transition_application_summary"} = artifact
      ),
      do: from_timeline_transition_application_summary(artifact)

  def from_artifact(
        %{"schema_contract" => "timeline_transition_application_report.v2"} = artifact
      ),
      do: from_timeline_transition_application_report(artifact)

  def from_artifact(%{"schema_contract" => "command_window_report.v2"} = artifact),
    do: from_command_window_report(artifact)

  def from_artifact(%{"schema_contract" => "maneuver_review_report.v2"} = artifact),
    do: from_maneuver_review_report(artifact)

  def from_artifact(%{"schema_contract" => "maneuver_recommendation.v1"} = artifact),
    do: from_maneuver_recommendation(artifact)

  def from_artifact(%{"schema_contract" => "maneuver_execution_delta.v1"} = artifact),
    do: from_maneuver_execution_delta(artifact)

  def from_artifact(%{"schema_contract" => "station_calendar_report.v2"} = artifact),
    do: from_station_calendar_report(artifact)

  def from_artifact(%{"schema_contract" => "station_reservation_report.v2"} = artifact),
    do: from_station_reservation_report(artifact)

  def from_artifact(%{"schema_contract" => "provider_counteroffer_report.v2"} = artifact),
    do: from_provider_counteroffer_report(artifact)

  def from_artifact(%{"schema_contract" => "link_capacity_report.v2"} = artifact),
    do: from_link_capacity_report(artifact)

  def from_artifact(%{"schema_contract" => "contact_allocation_report.v2"} = artifact),
    do: from_contact_allocation_report(artifact)

  def from_artifact(
        %{"schema_contract" => "contact_allocation_capacity_pack_summary.v2"} = artifact
      ),
      do: from_contact_allocation_capacity_pack_summary(artifact)

  def from_artifact(
        %{"schema_contract" => "contact_allocation_reservation_conflict_summary.v2"} = artifact
      ),
      do: from_contact_allocation_reservation_conflict_summary(artifact)

  def from_artifact(%{"schema_contract" => "contact_intent.v2"} = artifact),
    do: from_contact_intent(artifact)

  def from_artifact(%{"schema_contract" => "contact_filter_report.v2"} = artifact),
    do: from_contact_filter_report(artifact)

  def from_artifact(%{"schema_contract" => "candidate_rejection_report.v2"} = artifact),
    do: from_candidate_rejection_report(artifact)

  def from_artifact(%{"schema_contract" => "candidate_diff_report.v1"} = artifact),
    do: from_candidate_diff_report(artifact)

  def from_artifact(%{"schema_contract" => "invalidated_candidate.v1"} = artifact),
    do: from_invalidated_candidate(artifact)

  def from_artifact(%{"schema_contract" => "resource_filter_report.v2"} = artifact),
    do: from_resource_filter_report(artifact)

  def from_artifact(%{"schema_contract" => "freshness_report.v1"} = artifact),
    do: from_freshness_report(artifact)

  def from_artifact(%{"schema_contract" => "refresh_budget_report.v1"} = artifact),
    do: from_refresh_budget_report(artifact)

  def from_artifact(%{"schema_contract" => "resource_projection_report.v2"} = artifact),
    do: from_resource_projection_report(artifact)

  def from_artifact(%{"schema_contract" => "resource_projection_flow_summary.v2"} = artifact),
    do: from_resource_projection_flow_summary(artifact)

  def from_artifact(%{"schema_contract" => "constraint_report.v1"} = artifact),
    do: from_constraint_report(artifact)

  def from_artifact(%{"schema_contract" => "objective_satisfaction_report.v1"} = artifact),
    do: from_objective_satisfaction_report(artifact)

  def from_artifact(%{"schema_contract" => "policy_decision.v2"} = artifact),
    do: from_policy_decision(artifact)

  def from_artifact(%{"schema_contract" => "approval_requirement.v2"} = artifact),
    do: from_approval_requirement(artifact)

  def from_artifact(%{"schema_contract" => "contact_contention_report.v2"} = artifact),
    do: from_contact_contention_report(artifact)

  def from_artifact(%{"schema_contract" => "contact_contention_resolution_report.v2"} = artifact),
    do: from_contact_contention_resolution_report(artifact)

  def from_artifact(%{"schema_contract" => "branch_comparison_report.v1"} = artifact),
    do: from_branch_comparison_report(artifact)

  def from_artifact(%{"schema_contract" => "ranking_comparison_report.v1"} = artifact),
    do: from_ranking_comparison_report(artifact)

  def from_artifact(%{"schema_contract" => "score_term_report.v1"} = artifact),
    do: from_score_term_report(artifact)

  def from_artifact(%{"schema_contract" => "objective_tradeoff_report.v1"} = artifact),
    do: from_objective_tradeoff_report(artifact)

  def from_artifact(%{"schema_contract" => "pareto_frontier_report.v1"} = artifact),
    do: from_pareto_frontier_report(artifact)

  def from_artifact(%{"schema_contract" => "schema_validation_report.v1"} = artifact),
    do: from_schema_validation_report(artifact)

  def from_artifact(%{"schema_contract" => "schema_validation_batch_report.v1"} = artifact),
    do: from_schema_validation_batch_report(artifact)

  def from_artifact(%{"schema_contract" => "execution_report.v1"} = artifact),
    do: from_execution_report(artifact)

  def from_artifact(%{schema_contract: "operator_review_package.v2"} = artifact),
    do: stringify_operator_review_keys(artifact)

  def from_artifact(%{schema_contract: "timeline_feedback_report.v2"} = artifact),
    do: from_timeline_feedback_report(artifact)

  def from_artifact(%{schema_contract: "realized_activity.v1"} = artifact),
    do: from_realized_activity(artifact)

  def from_artifact(%{schema_contract: "realized_state_snapshot.v2"} = artifact),
    do: from_realized_state_snapshot(artifact)

  def from_artifact(%{schema_contract: "result_artifact.v2"} = artifact),
    do: from_result_artifact(artifact)

  def from_artifact(%{schema_version: 2, run: %{}, execution_report: %{}} = artifact),
    do: from_result_artifact(artifact)

  def from_artifact(%{schema_contract: "planned_activity.v2"} = artifact),
    do: from_planned_activity(artifact)

  def from_artifact(%{schema_contract: "candidate_refresh.v2"} = artifact),
    do: from_candidate_refresh_artifact(artifact)

  def from_artifact(%{schema_contract: "operational_timeline_report.v2"} = artifact),
    do: from_operational_timeline_report(artifact)

  def from_artifact(%{schema_contract: "timeline_diff_report.v2"} = artifact),
    do: from_timeline_diff_report(artifact)

  def from_artifact(%{schema_contract: "timeline_diff_summary.v1"} = artifact),
    do: from_timeline_diff_summary(artifact)

  def from_artifact(%{model: "artifact_only_timeline_diff_summary"} = artifact),
    do: from_timeline_diff_summary(artifact)

  def from_artifact(%{schema_contract: "timeline_dependency_impact_summary.v2"} = artifact),
    do: from_timeline_dependency_impact_summary(artifact)

  def from_artifact(%{model: "artifact_only_timeline_dependency_impact_summary"} = artifact),
    do: from_timeline_dependency_impact_summary(artifact)

  def from_artifact(%{schema_contract: "timeline_publication_summary.v2"} = artifact),
    do: from_timeline_publication_summary(artifact)

  def from_artifact(%{model: "artifact_only_timeline_publication_summary"} = artifact),
    do: from_timeline_publication_summary(artifact)

  def from_artifact(%{schema_contract: "timeline_activity_precondition_summary.v1"} = artifact),
    do: from_timeline_activity_precondition_summary(artifact)

  def from_artifact(%{model: "artifact_only_timeline_activity_precondition_summary"} = artifact),
    do: from_timeline_activity_precondition_summary(artifact)

  def from_artifact(%{schema_contract: "timeline_lifecycle_state_summary.v1"} = artifact),
    do: from_timeline_lifecycle_state_summary(artifact)

  def from_artifact(%{model: "artifact_only_timeline_lifecycle_state_summary"} = artifact),
    do: from_timeline_lifecycle_state_summary(artifact)

  def from_artifact(%{schema_contract: "timeline_activity_state.v2"} = artifact),
    do: from_timeline_activity_state(artifact)

  def from_artifact(%{model: "artifact_only_timeline_activity_state"} = artifact),
    do: from_timeline_activity_state(artifact)

  def from_artifact(%{schema_contract: "timeline_activity_status_state.v1"} = artifact),
    do: from_timeline_activity_status_state(artifact)

  def from_artifact(%{model: "artifact_only_timeline_activity_status_state"} = artifact),
    do: from_timeline_activity_status_state(artifact)

  def from_artifact(%{schema_contract: "timeline_activity_approval_state.v1"} = artifact),
    do: from_timeline_activity_approval_state(artifact)

  def from_artifact(%{model: "artifact_only_timeline_activity_approval_state"} = artifact),
    do: from_timeline_activity_approval_state(artifact)

  def from_artifact(%{schema_contract: "timeline_activity_lifecycle_state.v2"} = artifact),
    do: from_timeline_activity_lifecycle_state(artifact)

  def from_artifact(%{model: "artifact_only_timeline_activity_lifecycle_state"} = artifact),
    do: from_timeline_activity_lifecycle_state(artifact)

  def from_artifact(%{schema_contract: "timeline_preservation_report.v1"} = artifact),
    do: from_timeline_preservation_report(artifact)

  def from_artifact(%{model: "artifact_only_lifecycle_preservation_summary"} = artifact),
    do: from_timeline_preservation_report(artifact)

  def from_artifact(%{schema_contract: "timeline_preservation_status.v1"} = artifact),
    do: from_timeline_preservation_status(artifact)

  def from_artifact(%{model: "artifact_only_lifecycle_preservation_status"} = artifact),
    do: from_timeline_preservation_status(artifact)

  def from_artifact(%{schema_contract: "timeline_integrity_report.v2"} = artifact),
    do: from_timeline_integrity_report(artifact)

  def from_artifact(%{model: "artifact_only_timeline_integrity_summary"} = artifact),
    do: from_timeline_integrity_report(artifact)

  def from_artifact(%{schema_contract: "timeline_transition_application_summary.v2"} = artifact),
    do: from_timeline_transition_application_summary(artifact)

  def from_artifact(%{model: "artifact_only_timeline_transition_application_summary"} = artifact),
    do: from_timeline_transition_application_summary(artifact)

  def from_artifact(%{schema_contract: "timeline_transition_application_report.v2"} = artifact),
    do: from_timeline_transition_application_report(artifact)

  def from_artifact(%{schema_contract: "command_window_report.v2"} = artifact),
    do: from_command_window_report(artifact)

  def from_artifact(%{schema_contract: "maneuver_review_report.v2"} = artifact),
    do: from_maneuver_review_report(artifact)

  def from_artifact(%{schema_contract: "maneuver_recommendation.v1"} = artifact),
    do: from_maneuver_recommendation(artifact)

  def from_artifact(%{schema_contract: "maneuver_execution_delta.v1"} = artifact),
    do: from_maneuver_execution_delta(artifact)

  def from_artifact(%{schema_contract: "station_calendar_report.v2"} = artifact),
    do: from_station_calendar_report(artifact)

  def from_artifact(%{schema_contract: "station_reservation_report.v2"} = artifact),
    do: from_station_reservation_report(artifact)

  def from_artifact(%{schema_contract: "provider_counteroffer_report.v2"} = artifact),
    do: from_provider_counteroffer_report(artifact)

  def from_artifact(%{schema_contract: "link_capacity_report.v2"} = artifact),
    do: from_link_capacity_report(artifact)

  def from_artifact(%{schema_contract: "contact_allocation_report.v2"} = artifact),
    do: from_contact_allocation_report(artifact)

  def from_artifact(%{schema_contract: "contact_allocation_capacity_pack_summary.v2"} = artifact),
    do: from_contact_allocation_capacity_pack_summary(artifact)

  def from_artifact(
        %{schema_contract: "contact_allocation_reservation_conflict_summary.v2"} = artifact
      ),
      do: from_contact_allocation_reservation_conflict_summary(artifact)

  def from_artifact(%{schema_contract: "contact_intent.v2"} = artifact),
    do: from_contact_intent(artifact)

  def from_artifact(%{schema_contract: "contact_filter_report.v2"} = artifact),
    do: from_contact_filter_report(artifact)

  def from_artifact(%{schema_contract: "candidate_rejection_report.v2"} = artifact),
    do: from_candidate_rejection_report(artifact)

  def from_artifact(%{schema_contract: "candidate_diff_report.v1"} = artifact),
    do: from_candidate_diff_report(artifact)

  def from_artifact(%{schema_contract: "invalidated_candidate.v1"} = artifact),
    do: from_invalidated_candidate(artifact)

  def from_artifact(%{schema_contract: "resource_filter_report.v2"} = artifact),
    do: from_resource_filter_report(artifact)

  def from_artifact(%{schema_contract: "freshness_report.v1"} = artifact),
    do: from_freshness_report(artifact)

  def from_artifact(%{schema_contract: "refresh_budget_report.v1"} = artifact),
    do: from_refresh_budget_report(artifact)

  def from_artifact(%{schema_contract: "model_acceptance_report.v1"} = artifact),
    do: from_model_acceptance_report(artifact)

  def from_artifact(%{schema_contract: "validation_safety_case_summary.v2"} = artifact),
    do: from_validation_safety_case_summary(artifact)

  def from_artifact(%{schema_contract: "resource_projection_report.v2"} = artifact),
    do: from_resource_projection_report(artifact)

  def from_artifact(%{schema_contract: "resource_projection_flow_summary.v2"} = artifact),
    do: from_resource_projection_flow_summary(artifact)

  def from_artifact(%{schema_contract: "constraint_report.v1"} = artifact),
    do: from_constraint_report(artifact)

  def from_artifact(%{schema_contract: "objective_satisfaction_report.v1"} = artifact),
    do: from_objective_satisfaction_report(artifact)

  def from_artifact(%{schema_contract: "policy_decision.v2"} = artifact),
    do: from_policy_decision(artifact)

  def from_artifact(%{schema_contract: "approval_requirement.v2"} = artifact),
    do: from_approval_requirement(artifact)

  def from_artifact(%{schema_contract: "contact_contention_report.v2"} = artifact),
    do: from_contact_contention_report(artifact)

  def from_artifact(%{schema_contract: "contact_contention_resolution_report.v2"} = artifact),
    do: from_contact_contention_resolution_report(artifact)

  def from_artifact(%{schema_contract: "branch_comparison_report.v1"} = artifact),
    do: from_branch_comparison_report(artifact)

  def from_artifact(%{schema_contract: "ranking_comparison_report.v1"} = artifact),
    do: from_ranking_comparison_report(artifact)

  def from_artifact(%{schema_contract: "score_term_report.v1"} = artifact),
    do: from_score_term_report(artifact)

  def from_artifact(%{schema_contract: "objective_tradeoff_report.v1"} = artifact),
    do: from_objective_tradeoff_report(artifact)

  def from_artifact(%{schema_contract: "pareto_frontier_report.v1"} = artifact),
    do: from_pareto_frontier_report(artifact)

  def from_artifact(%{schema_contract: "schema_validation_report.v1"} = artifact),
    do: from_schema_validation_report(artifact)

  def from_artifact(%{schema_contract: "schema_validation_batch_report.v1"} = artifact),
    do: from_schema_validation_batch_report(artifact)

  def from_artifact(%{schema_contract: "execution_report.v1"} = artifact),
    do: from_execution_report(artifact)

  def from_artifact(%{schema_contract: "operational_readiness_report.v2"} = artifact),
    do: from_operational_readiness_report(artifact)

  def from_artifact(%{schema_contract: "quality_gate_report.v2"} = artifact),
    do: from_quality_gate_report(artifact)

  def from_artifact(%{schema_version: 2} = artifact),
    do: from_campaign_artifact(artifact)

  def from_artifact(%{schema_version: 3} = artifact),
    do: from_repair_artifact(artifact)

  def from_artifact(%{schema_version: 4} = artifact),
    do: from_strategy_artifact(artifact)

  def from_artifact(%{} = artifact) do
    contract = unsupported_operator_review_contract(artifact)

    raise ArgumentError,
          "unsupported operator review artifact contract #{inspect(contract)}; " <>
            "supported contracts: #{supported_operator_review_contracts()}"
  end

  def from_artifact(_artifact) do
    raise ArgumentError, "operator review artifact must be a map"
  end

  defp unsupported_operator_review_contract(%{} = artifact) do
    case artifact |> stringify_operator_review_keys() |> Map.get("schema_contract") do
      contract when is_binary(contract) and contract != "" -> contract
      nil -> "unknown"
      contract when is_atom(contract) -> Atom.to_string(contract)
      contract -> inspect(contract)
    end
  end

  defp supported_operator_review_contracts do
    capabilities()
    |> Map.fetch!(:source_artifact_types)
    |> Enum.join(", ")
  end

  defp stringify_operator_review_keys(%{} = map) do
    Map.new(map, fn
      {key, value} when is_atom(key) ->
        {Atom.to_string(key), stringify_operator_review_keys(value)}

      {key, value} ->
        {key, stringify_operator_review_keys(value)}
    end)
  end

  defp stringify_operator_review_keys(values) when is_list(values),
    do: Enum.map(values, &stringify_operator_review_keys/1)

  defp stringify_operator_review_keys(value), do: value

  @doc "Known model limits as strings."
  def model_limits, do: capabilities() |> Map.fetch!(:known_limits) |> Enum.map(&Atom.to_string/1)
end
