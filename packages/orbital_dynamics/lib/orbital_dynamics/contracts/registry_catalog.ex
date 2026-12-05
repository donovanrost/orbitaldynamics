defmodule OrbitalDynamics.Contracts.RegistryCatalog do
  @moduledoc false

  # Every module implementing `OrbitalDynamics.Artifact.Contract` that belongs in
  # the public schema catalogue. Adding a contract module here publishes its
  # contracts for validation, export, lint and capability reporting.
  @modules [
    OrbitalDynamics.Contracts.PlannedActivityRegistryContracts,
    OrbitalDynamics.Contracts.ValidationRegistryContracts,
    OrbitalDynamics.Contracts.CampaignRegistryContracts,
    OrbitalDynamics.Contracts.CampaignPlanSpec,
    OrbitalDynamics.Contracts.CandidateRefreshRegistryContracts,
    OrbitalDynamics.OrbitData.AcceptedStateContract,
    OrbitalDynamics.Contracts.ValidationAcceptanceRegistryContracts,
    OrbitalDynamics.Contracts.ValidationPolicyRegistryContracts,
    OrbitalDynamics.Contracts.LintRegistryContracts,
    OrbitalDynamics.Contracts.StudyResultRegistryContracts,
    OrbitalDynamics.Contracts.OptimizationRegistryContracts,
    OrbitalDynamics.Optimizer.LocalSearchCertificate.Contract,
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
    OrbitalDynamics.Contracts.PlanChangeRegistryContracts,
    OrbitalDynamics.Contracts.TimelineFeedbackStateRegistryContracts,
    OrbitalDynamics.Contracts.RealizedStateRegistryContracts,
    OrbitalDynamics.Contracts.ResourceProjectionRegistryContracts,
    OrbitalDynamics.Contracts.ResourceFilterRegistryContracts,
    OrbitalDynamics.Contracts.ContactFilterRegistryContracts,
    OrbitalDynamics.Contracts.ResourceSummaryRegistryContracts,
    OrbitalDynamics.ResourceStateTrace.Contract,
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
    OrbitalDynamics.ActivityTemplateCatalog.Contract,
    OrbitalDynamics.Contracts.ProposedContactRegistryContracts,
    OrbitalDynamics.Contracts.ContactIntentRegistryContracts,
    OrbitalDynamics.Contracts.CommandWindowRegistryContracts,
    OrbitalDynamics.Communications.DownlinkLinkBudget.Contract,
    OrbitalDynamics.Contracts.LinkCapacityRegistryContracts,
    OrbitalDynamics.Contracts.RelayDataPathRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationReportSpec,
    OrbitalDynamics.Contracts.ContactAllocationSummaryRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationReservationConflictRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationStationPressureRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationCapacityPackRegistryContracts,
    OrbitalDynamics.Contracts.ContactAllocationProviderReservationRegistryContracts
  ]

  @index (for module <- @modules, name <- Map.keys(module.contracts()), reduce: %{} do
            index ->
              if Map.has_key?(index, name),
                do: raise(ArgumentError, "contract #{name} is declared by more than one module"),
                else: Map.put(index, name, module)
          end)

  @contracts Map.new(@index, fn {name, module} -> {name, Map.fetch!(module.contracts(), name)} end)

  def modules, do: @modules

  def contracts, do: @contracts

  def fetch(name) when is_binary(name) do
    case Map.fetch(@index, name) do
      {:ok, module} -> {:ok, module, Map.fetch!(@contracts, name)}
      :error -> :error
    end
  end

  def fetch(_name), do: :error
end
