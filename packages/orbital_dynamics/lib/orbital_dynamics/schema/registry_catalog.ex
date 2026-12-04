defmodule OrbitalDynamics.Schema.RegistryCatalog do
  @moduledoc false

  # Every module implementing `OrbitalDynamics.Artifact.Contract` that belongs in
  # the public schema catalogue. Adding a contract module here publishes its
  # contracts for validation, export, lint and capability reporting.
  @modules [
    OrbitalDynamics.Schema.PlannedActivityRegistryContracts,
    OrbitalDynamics.Schema.ValidationRegistryContracts,
    OrbitalDynamics.Schema.CampaignRegistryContracts,
    OrbitalDynamics.Schema.CandidateRefreshRegistryContracts,
    OrbitalDynamics.Schema.AcceptedStateRegistryContracts,
    OrbitalDynamics.Schema.ValidationAcceptanceRegistryContracts,
    OrbitalDynamics.Schema.ValidationPolicyRegistryContracts,
    OrbitalDynamics.Schema.LintRegistryContracts,
    OrbitalDynamics.Schema.StudyResultRegistryContracts,
    OrbitalDynamics.Schema.OptimizationRegistryContracts,
    OrbitalDynamics.Schema.TimelineTransitionRegistryContracts,
    OrbitalDynamics.Schema.TimelinePreservationRegistryContracts,
    OrbitalDynamics.Schema.TimelineActivityStateRegistryContracts,
    OrbitalDynamics.Schema.TimelineDiffRegistryContracts,
    OrbitalDynamics.Schema.TimelineIntegrityRegistryContracts,
    OrbitalDynamics.Schema.TimelinePublicationRegistryContracts,
    OrbitalDynamics.Schema.OperationalTimelineRegistryContracts,
    OrbitalDynamics.Schema.ObjectiveAnalysisRegistryContracts,
    OrbitalDynamics.Schema.StrategyManeuverRegistryContracts,
    OrbitalDynamics.Schema.ExecutionReproducibilityRegistryContracts,
    OrbitalDynamics.Schema.ApprovalPolicyRegistryContracts,
    OrbitalDynamics.Schema.OperatorReviewRegistryContracts,
    OrbitalDynamics.Schema.PlanChangeRegistryContracts,
    OrbitalDynamics.Schema.TimelineFeedbackStateRegistryContracts,
    OrbitalDynamics.Schema.RealizedStateRegistryContracts,
    OrbitalDynamics.Schema.ResourceProjectionRegistryContracts,
    OrbitalDynamics.Schema.ResourceFilterRegistryContracts,
    OrbitalDynamics.Schema.ContactFilterRegistryContracts,
    OrbitalDynamics.Schema.ResourceSummaryRegistryContracts,
    OrbitalDynamics.Schema.ResourceStateTraceRegistryContracts,
    OrbitalDynamics.Schema.ModelCapabilityRegistryContracts,
    OrbitalDynamics.Schema.QualityGateRegistryContracts,
    OrbitalDynamics.Schema.OperationalQualityGateRegistryContracts,
    OrbitalDynamics.Schema.OperationalReadinessRegistryContracts,
    OrbitalDynamics.Schema.CadenceImportRegistryContracts,
    OrbitalDynamics.Schema.ProviderCounterofferRegistryContracts,
    OrbitalDynamics.Schema.StationReservationHoldRegistryContracts,
    OrbitalDynamics.Schema.StationReservationRegistryContracts,
    OrbitalDynamics.Schema.StationCalendarRegistryContracts,
    OrbitalDynamics.Schema.ContactContentionRegistryContracts,
    OrbitalDynamics.Schema.ActivityTemplateRegistryContracts,
    OrbitalDynamics.Schema.ProposedContactRegistryContracts,
    OrbitalDynamics.Schema.ContactIntentRegistryContracts,
    OrbitalDynamics.Schema.CommandWindowRegistryContracts,
    OrbitalDynamics.Schema.DownlinkLinkBudgetRegistryContracts,
    OrbitalDynamics.Schema.LinkCapacityRegistryContracts,
    OrbitalDynamics.Schema.RelayDataPathRegistryContracts,
    OrbitalDynamics.Schema.ContactAllocationReportRegistryContracts,
    OrbitalDynamics.Schema.ContactAllocationSummaryRegistryContracts,
    OrbitalDynamics.Schema.ContactAllocationReservationConflictRegistryContracts,
    OrbitalDynamics.Schema.ContactAllocationStationPressureRegistryContracts,
    OrbitalDynamics.Schema.ContactAllocationCapacityPackRegistryContracts,
    OrbitalDynamics.Schema.ContactAllocationProviderReservationRegistryContracts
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
