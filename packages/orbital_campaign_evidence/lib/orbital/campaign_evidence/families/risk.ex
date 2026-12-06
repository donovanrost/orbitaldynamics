defmodule Orbital.CampaignEvidence.Families.Risk do
  @moduledoc """
  The risk stage's registry: the risk indicator rows each family's provenance summary yields.
  Declarations live in `Families.<Family>.Risk.declaration/0`; the engine is `Orbital.Lineage.Risk`.

  A declaration is the engine's (`gate`, `rows`) plus `suppressed_by`, an `Orbital.Lineage.Match`
  spec (over `Families.RiskKinds`): the family yields no rows when the branch's own events already
  carry an indicator it matches.
  """

  alias Orbital.CampaignEvidence.Families.{Provenance, RiskKinds}
  alias Orbital.Lineage.{Match, Risk}

  # The order the rows of a candidate source are concatenated in.
  @families [
    contact_allocation: Orbital.CampaignEvidence.Families.ContactAllocation.Risk,
    candidate_diff: Orbital.CampaignEvidence.Families.CandidateDiff.Risk,
    timeline_diff: Orbital.CampaignEvidence.Families.TimelineDiff.Risk,
    candidate_rejection: Orbital.CampaignEvidence.Families.CandidateRejection.Risk,
    contact_filter: Orbital.CampaignEvidence.Families.ContactFilter.Risk,
    command_window: Orbital.CampaignEvidence.Families.CommandWindow.Risk,
    objective_gap: Orbital.CampaignEvidence.Families.ObjectiveGap.Risk,
    timeline_feedback: Orbital.CampaignEvidence.Families.TimelineFeedback.Risk,
    operational_timeline: Orbital.CampaignEvidence.Families.OperationalTimeline.Risk,
    maneuver_review: Orbital.CampaignEvidence.Families.ManeuverReview.Risk,
    link_capacity: Orbital.CampaignEvidence.Families.LinkCapacity.Risk,
    station_calendar: Orbital.CampaignEvidence.Families.StationCalendar.Risk,
    operational_readiness: Orbital.CampaignEvidence.Families.OperationalReadiness.Risk,
    provider_counteroffer: Orbital.CampaignEvidence.Families.ProviderCounteroffer.Risk,
    quality_gate: Orbital.CampaignEvidence.Families.QualityGate.Risk,
    schema_validation: Orbital.CampaignEvidence.Families.SchemaValidation.Risk,
    freshness: Orbital.CampaignEvidence.Families.Freshness.Risk,
    refresh_budget: Orbital.CampaignEvidence.Families.RefreshBudget.Risk,
    validation_safety_case: Orbital.CampaignEvidence.Families.ValidationSafetyCase.Risk,
    model_acceptance: Orbital.CampaignEvidence.Families.ModelAcceptance.Risk,
    timeline_activity_state: Orbital.CampaignEvidence.Families.TimelineActivityState.Risk,
    timeline_dependency_impact:
      Orbital.CampaignEvidence.Families.TimelineDependencyImpact.Risk,
    timeline_activity_precondition:
      Orbital.CampaignEvidence.Families.TimelineActivityPrecondition.Risk,
    timeline_integrity: Orbital.CampaignEvidence.Families.TimelineIntegrity.Risk,
    timeline_lifecycle_state:
      Orbital.CampaignEvidence.Families.TimelineLifecycleState.Risk,
    timeline_publication: Orbital.CampaignEvidence.Families.TimelinePublication.Risk,
    timeline_transition_application:
      Orbital.CampaignEvidence.Families.TimelineTransitionApplication.Risk
  ]

  @doc "The families that yield risk rows, in row order."
  def families, do: Keyword.keys(@families)

  @doc """
  The risk rows of `family` for its provenance summary. `names` restricts the result to the
  named row declarations (default all), in declaration order.
  """
  @spec rows(atom(), map(), [atom()] | :all) :: [map()]
  def rows(family, summary, names \\ :all) do
    declaration = declaration(family)

    declaration =
      if names == :all,
        do: declaration,
        else: %{declaration | rows: Enum.filter(declaration.rows, &(&1[:name] in names))}

    Risk.rows(declaration, summary)
  end

  @doc """
  The risk indicators the provenance of a branch's candidate source adds to the indicators its
  events yield (`event_risks`): the rows of every family the events do not already cover.
  """
  @spec indicators(map(), [map()]) :: [map()]
  def indicators(%{"scope" => scope} = candidate_source, event_risks)
      when scope in ["branch", "branch_generated"] do
    table = RiskKinds.table()

    Enum.flat_map(@families, fn {family, module} ->
      declaration = module.declaration()

      if Enum.any?(event_risks, &Match.holds?(declaration.suppressed_by, &1, table)) do
        []
      else
        Risk.rows(declaration, Provenance.replay(family, candidate_source))
      end
    end)
  end

  def indicators(_candidate_source, _event_risks), do: []

  defp declaration(family), do: @families |> Keyword.fetch!(family) |> then(& &1.declaration())
end
