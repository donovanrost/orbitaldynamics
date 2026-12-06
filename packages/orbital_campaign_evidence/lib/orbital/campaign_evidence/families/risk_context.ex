defmodule Orbital.CampaignEvidence.Families.RiskContext do
  @moduledoc """
  The risk-context stage's registry: the recommendation context each family's risk rows
  contribute. Declarations live in `Families.<Family>.RiskContext.declaration/0`; the engine is
  `Orbital.Lineage.Context`.

  `all/1` is the whole recommendation context: the contexts of every family, merged (their keys
  are disjoint, which the registry test checks).
  """

  alias Orbital.Lineage.Context

  @families %{
    approval_boundary: Orbital.CampaignEvidence.Families.ApprovalBoundary.RiskContext,
    capacity_pack: Orbital.CampaignEvidence.Families.CapacityPack.RiskContext,
    contact_allocation: Orbital.CampaignEvidence.Families.ContactAllocation.RiskContext,
    contact_contention: Orbital.CampaignEvidence.Families.ContactContention.RiskContext,
    contact_contention_resolution:
      Orbital.CampaignEvidence.Families.ContactContentionResolution.RiskContext,
    contact_filter: Orbital.CampaignEvidence.Families.ContactFilter.RiskContext,
    contact_intent: Orbital.CampaignEvidence.Families.ContactIntent.RiskContext,
    execution_success_feedback:
      Orbital.CampaignEvidence.Families.ExecutionSuccessFeedback.RiskContext,
    freshness: Orbital.CampaignEvidence.Families.Freshness.RiskContext,
    link_capacity: Orbital.CampaignEvidence.Families.LinkCapacity.RiskContext,
    maneuver_execution_uncertainty:
      Orbital.CampaignEvidence.Families.ManeuverExecutionUncertainty.RiskContext,
    model_acceptance: Orbital.CampaignEvidence.Families.ModelAcceptance.RiskContext,
    objective_satisfaction:
      Orbital.CampaignEvidence.Families.ObjectiveSatisfaction.RiskContext,
    objective_tradeoff: Orbital.CampaignEvidence.Families.ObjectiveTradeoff.RiskContext,
    operational_feedback:
      Orbital.CampaignEvidence.Families.OperationalFeedback.RiskContext,
    provider_reservation_request:
      Orbital.CampaignEvidence.Families.ProviderReservationRequest.RiskContext,
    refresh_budget: Orbital.CampaignEvidence.Families.RefreshBudget.RiskContext,
    relay_data_path: Orbital.CampaignEvidence.Families.RelayDataPath.RiskContext,
    resource_filter: Orbital.CampaignEvidence.Families.ResourceFilter.RiskContext,
    resource_margin: Orbital.CampaignEvidence.Families.ResourceMargin.RiskContext,
    resource_projection: Orbital.CampaignEvidence.Families.ResourceProjection.RiskContext,
    schema_validation: Orbital.CampaignEvidence.Families.SchemaValidation.RiskContext,
    score_term: Orbital.CampaignEvidence.Families.ScoreTerm.RiskContext,
    station_calendar: Orbital.CampaignEvidence.Families.StationCalendar.RiskContext,
    station_reservation_conflict:
      Orbital.CampaignEvidence.Families.StationReservationConflict.RiskContext,
    station_reservation_hold_import_readiness:
      Orbital.CampaignEvidence.Families.StationReservationHoldImportReadiness.RiskContext,
    timeline_activity_lifecycle_state:
      Orbital.CampaignEvidence.Families.TimelineActivityLifecycleState.RiskContext,
    timeline_activity_precondition:
      Orbital.CampaignEvidence.Families.TimelineActivityPrecondition.RiskContext,
    timeline_dependency_impact:
      Orbital.CampaignEvidence.Families.TimelineDependencyImpact.RiskContext,
    timeline_integrity: Orbital.CampaignEvidence.Families.TimelineIntegrity.RiskContext,
    timeline_lifecycle_state:
      Orbital.CampaignEvidence.Families.TimelineLifecycleState.RiskContext,
    timeline_preservation:
      Orbital.CampaignEvidence.Families.TimelinePreservation.RiskContext,
    timeline_publication:
      Orbital.CampaignEvidence.Families.TimelinePublication.RiskContext,
    validation_safety_case:
      Orbital.CampaignEvidence.Families.ValidationSafetyCase.RiskContext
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
