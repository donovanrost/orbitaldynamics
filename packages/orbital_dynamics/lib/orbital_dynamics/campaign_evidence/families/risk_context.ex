defmodule OrbitalDynamics.CampaignEvidence.Families.RiskContext do
  @moduledoc """
  The risk-context stage's registry: the recommendation context each family's risk rows
  contribute. Declarations live in `Families.<Family>.RiskContext.declaration/0`; the engine is
  `Orbital.Lineage.Context`.

  `all/1` is the whole recommendation context: the contexts of every family, merged (their keys
  are disjoint, which the registry test checks).
  """

  alias Orbital.Lineage.Context

  @families %{
    approval_boundary: OrbitalDynamics.CampaignEvidence.Families.ApprovalBoundary.RiskContext,
    capacity_pack: OrbitalDynamics.CampaignEvidence.Families.CapacityPack.RiskContext,
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.RiskContext,
    contact_contention: OrbitalDynamics.CampaignEvidence.Families.ContactContention.RiskContext,
    contact_contention_resolution:
      OrbitalDynamics.CampaignEvidence.Families.ContactContentionResolution.RiskContext,
    contact_filter: OrbitalDynamics.CampaignEvidence.Families.ContactFilter.RiskContext,
    contact_intent: OrbitalDynamics.CampaignEvidence.Families.ContactIntent.RiskContext,
    execution_success_feedback:
      OrbitalDynamics.CampaignEvidence.Families.ExecutionSuccessFeedback.RiskContext,
    freshness: OrbitalDynamics.CampaignEvidence.Families.Freshness.RiskContext,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.RiskContext,
    maneuver_execution_uncertainty:
      OrbitalDynamics.CampaignEvidence.Families.ManeuverExecutionUncertainty.RiskContext,
    model_acceptance: OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.RiskContext,
    objective_satisfaction:
      OrbitalDynamics.CampaignEvidence.Families.ObjectiveSatisfaction.RiskContext,
    objective_tradeoff: OrbitalDynamics.CampaignEvidence.Families.ObjectiveTradeoff.RiskContext,
    operational_feedback:
      OrbitalDynamics.CampaignEvidence.Families.OperationalFeedback.RiskContext,
    provider_reservation_request:
      OrbitalDynamics.CampaignEvidence.Families.ProviderReservationRequest.RiskContext,
    refresh_budget: OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.RiskContext,
    relay_data_path: OrbitalDynamics.CampaignEvidence.Families.RelayDataPath.RiskContext,
    resource_filter: OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.RiskContext,
    resource_margin: OrbitalDynamics.CampaignEvidence.Families.ResourceMargin.RiskContext,
    resource_projection: OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.RiskContext,
    schema_validation: OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.RiskContext,
    score_term: OrbitalDynamics.CampaignEvidence.Families.ScoreTerm.RiskContext,
    station_calendar: OrbitalDynamics.CampaignEvidence.Families.StationCalendar.RiskContext,
    station_reservation_conflict:
      OrbitalDynamics.CampaignEvidence.Families.StationReservationConflict.RiskContext,
    station_reservation_hold_import_readiness:
      OrbitalDynamics.CampaignEvidence.Families.StationReservationHoldImportReadiness.RiskContext,
    timeline_activity_lifecycle_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityLifecycleState.RiskContext,
    timeline_activity_precondition:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.RiskContext,
    timeline_dependency_impact:
      OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.RiskContext,
    timeline_integrity: OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.RiskContext,
    timeline_lifecycle_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.RiskContext,
    timeline_preservation:
      OrbitalDynamics.CampaignEvidence.Families.TimelinePreservation.RiskContext,
    timeline_publication:
      OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.RiskContext,
    validation_safety_case:
      OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.RiskContext
  }

  # Contexts the contracts and the manifest rows treat as one unit.
  @groups %{
    validation_refresh: [
      :freshness,
      :model_acceptance,
      :refresh_budget,
      :schema_validation,
      :validation_safety_case
    ]
  }

  @doc "The families that contribute a recommendation context, sorted."
  def families, do: @families |> Map.keys() |> Enum.sort()

  @doc "The contexts, sorted: every family that is in no group, and each group."
  def contexts do
    grouped = @groups |> Map.values() |> List.flatten()
    Enum.sort((families() -- grouped) ++ Map.keys(@groups))
  end

  @doc "The context keys of `context` (a family or a group)."
  def context_keys(context), do: context |> members() |> Enum.flat_map(&family_keys/1)

  @doc "Every context key of every family, in registry order."
  def all_context_keys, do: Enum.flat_map(families(), &family_keys/1)

  @doc "The `{key, risk keys}` pairs of `context` (the keys carry the family prefix)."
  def field_pairs(context),
    do: context |> members() |> Enum.flat_map(&(&1 |> declaration() |> Context.field_pairs()))

  @doc "The context a family or group contributes for the `risks` of a recommendation."
  def context(context, risks) do
    context
    |> members()
    |> Enum.reduce(%{}, fn family, merged ->
      Map.merge(merged, family |> declaration() |> Context.context(risks))
    end)
  end

  @doc """
  The context of every family for the `risks` of a recommendation. `inputs` replaces the risks one
  family reads (`%{resource_margin: rows}`).
  """
  def all(risks, inputs \\ %{}) do
    Enum.reduce(families(), %{}, fn family, context ->
      Map.merge(context, context(family, Map.get(inputs, family, risks)))
    end)
  end

  defp members(context), do: Map.get(@groups, context, [context])
  defp family_keys(family), do: family |> declaration() |> Context.context_keys()
  defp declaration(family), do: @families |> Map.fetch!(family) |> then(& &1.declaration())
end
