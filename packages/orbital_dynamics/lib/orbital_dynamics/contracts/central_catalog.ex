defmodule OrbitalDynamics.Contracts.CentralCatalog do
  @moduledoc """
  The orbital_dynamics catalogue: contract modules that have not yet moved to
  the package that produces them.

  This list shrinks during C5 as artifacts are converted to specs beside their
  producers. Registered under `:artifact_catalogs` in `mix.exs`; the full
  aggregate over every package is `OrbitalDynamics.Contracts.RegistryCatalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @modules [
    OrbitalDynamics.Contracts.PlannedActivityRegistryContracts,
    OrbitalDynamics.Contracts.ValidationRegistryContracts,
    OrbitalDynamics.Contracts.CampaignRegistryContracts,
    OrbitalDynamics.Contracts.CampaignPlanSpec,
    OrbitalDynamics.CandidateRefresh.CandidateActivitySpec,
    OrbitalDynamics.CandidateRefresh.CandidateDiffReportSpec,
    OrbitalDynamics.CandidateRefresh.CandidateDiffRowSpec,
    OrbitalDynamics.CandidateRefresh.CandidateRefreshExecutionSpec,
    OrbitalDynamics.CandidateRefresh.CandidateRefreshSpec,
    OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec,
    OrbitalDynamics.CandidateRefresh.FreshnessReportSpec,
    OrbitalDynamics.CandidateRefresh.InvalidatedCandidateSpec,
    OrbitalDynamics.CampaignPlanner.PlanDeltaSpec,
    OrbitalDynamics.CampaignPlanner.RealizedActivitySpec,
    OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec,
    OrbitalDynamics.CandidateRefresh.RefreshBudgetReportSpec,
    OrbitalDynamics.CandidateRefresh.RefreshedWindowSpec,
    OrbitalDynamics.CandidateRefresh.RemainingHorizonSpec,
    OrbitalDynamics.CandidateRefresh.SourceWindowLineageSpec,
    OrbitalDynamics.Contracts.ValidationAcceptanceRegistryContracts,
    OrbitalDynamics.Contracts.ValidationPolicyRegistryContracts,
    OrbitalDynamics.Contracts.LintRegistryContracts,
    OrbitalDynamics.Contracts.StudyResultRegistryContracts,
    OrbitalDynamics.Contracts.OptimizationRegistryContracts,
    OrbitalDynamics.Contracts.TimelineTransitionRegistryContracts,
    OrbitalDynamics.Contracts.TimelinePreservationRegistryContracts,
    OrbitalDynamics.Contracts.TimelineActivityStateRegistryContracts,
    OrbitalDynamics.Contracts.TimelineDiffRegistryContracts,
    OrbitalDynamics.Contracts.TimelineIntegrityRegistryContracts,
    OrbitalDynamics.Contracts.TimelinePublicationRegistryContracts,
    OrbitalDynamics.Contracts.OperationalTimelineRegistryContracts,
    OrbitalDynamics.Contracts.ObjectiveAnalysisRegistryContracts,
    OrbitalDynamics.Contracts.StrategyManeuverRegistryContracts,
    OrbitalDynamics.Contracts.ExecutionReproducibilityRegistryContracts,
    OrbitalDynamics.Contracts.ApprovalPolicyRegistryContracts,
    OrbitalDynamics.Contracts.OperatorReviewRegistryContracts,
    OrbitalDynamics.Contracts.TimelineFeedbackStateRegistryContracts,
    OrbitalDynamics.Contracts.ResourceProjectionRegistryContracts,
    OrbitalDynamics.Contracts.ResourceFilterRegistryContracts,
    OrbitalDynamics.Contracts.ContactFilterRegistryContracts,
    OrbitalDynamics.Contracts.ResourceSummaryRegistryContracts,
    OrbitalDynamics.Contracts.ModelCapabilityRegistryContracts,
    OrbitalDynamics.Contracts.QualityGateRegistryContracts,
    OrbitalDynamics.Contracts.OperationalQualityGateRegistryContracts,
    OrbitalDynamics.Contracts.OperationalReadinessRegistryContracts,
    OrbitalDynamics.Contracts.CadenceImportRegistryContracts,
    OrbitalDynamics.Contracts.ProviderCounterofferRegistryContracts,
    OrbitalDynamics.Contracts.StationReservationHoldRegistryContracts,
    OrbitalDynamics.Contracts.StationReservationRegistryContracts,
    OrbitalDynamics.Contracts.StationCalendarRegistryContracts,
    OrbitalDynamics.Contracts.ContactContentionRegistryContracts,
    OrbitalDynamics.Contracts.ProposedContactRegistryContracts,
    OrbitalDynamics.Contracts.ContactIntentRegistryContracts,
    OrbitalDynamics.Contracts.CommandWindowRegistryContracts,
    OrbitalDynamics.Contracts.LinkCapacityRegistryContracts,
    OrbitalDynamics.Contracts.RelayDataPathRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationReportSpec,
    OrbitalDynamics.Contracts.ContactAllocationSummaryRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationReservationConflictRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationStationPressureRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationCapacityPackRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationProviderReservationRegistryContracts
  ]

  @impl true
  def contract_modules, do: @modules

  @impl true
  def infer(artifact, opts) when is_map(artifact),
    do:
      OrbitalDynamics.Contracts.Inference.resolve(
        artifact,
        opts,
        Orbital.Artifact.Catalog.contracts()
      )

  def infer(_artifact, _opts), do: :pass
end
