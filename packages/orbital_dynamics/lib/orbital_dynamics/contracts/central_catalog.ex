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
    OrbitalDynamics.CadenceImport.ManifestSpec,
    OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec,
    OrbitalDynamics.OperationalReadiness.ExecutionBoundarySummarySpec,
    OrbitalDynamics.OperationalReadiness.GateSummarySpec,
    OrbitalDynamics.OperationalReadiness.ImportEligibilitySummarySpec,
    OrbitalDynamics.OperationalReadiness.QualityGateImportReadinessSummarySpec,
    OrbitalDynamics.OperationalReadiness.QualityGateOperatorTrainingSummarySpec,
    OrbitalDynamics.OperationalReadiness.QualityGateSchemaValidationSummarySpec,
    OrbitalDynamics.OperationalReadiness.QualityGateSummarySpec,
    OrbitalDynamics.OperationalReadiness.QualityGateUnavailableResourceSummarySpec,
    OrbitalDynamics.OperationalReadiness.ReportSpec,
    OrbitalDynamics.OperatorReview.ExecutionReportSpec,
    OrbitalDynamics.OperatorReview.PackageSpec,
    OrbitalDynamics.TimelineFeedback.ReportSpec,
    OrbitalDynamics.CampaignPlanner.PlanDeltaSpec,
    OrbitalDynamics.CampaignPlanner.RealizedActivitySpec,
    OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec,
    OrbitalDynamics.CandidateRefresh.RefreshBudgetReportSpec,
    OrbitalDynamics.CandidateRefresh.RefreshedWindowSpec,
    OrbitalDynamics.CandidateRefresh.RemainingHorizonSpec,
    OrbitalDynamics.CandidateRefresh.SourceWindowLineageSpec,
    OrbitalDynamics.Contracts.LintRegistryContracts,
    OrbitalDynamics.Contracts.OptimizationRegistryContracts,
    OrbitalDynamics.Contracts.ObjectiveAnalysisRegistryContracts,
    OrbitalDynamics.Contracts.ApprovalPolicyRegistryContracts,
    OrbitalDynamics.Contracts.ContactFilterRegistryContracts,
    OrbitalDynamics.Contracts.QualityGateRegistryContracts,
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
