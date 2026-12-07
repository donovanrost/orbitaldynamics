defmodule Orbital.ReplanningEvidence.Families.Risk do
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
    contact_allocation: Orbital.ReplanningEvidence.Families.ContactAllocation.Risk,
    candidate_diff: Orbital.ReplanningEvidence.Families.CandidateDiff.Risk,
    timeline_diff: Orbital.ReplanningEvidence.Families.TimelineDiff.Risk,
    candidate_rejection: Orbital.ReplanningEvidence.Families.CandidateRejection.Risk,
    contact_filter: Orbital.ReplanningEvidence.Families.ContactFilter.Risk,
    command_window: Orbital.ReplanningEvidence.Families.CommandWindow.Risk,
    objective_gap: Orbital.ReplanningEvidence.Families.ObjectiveGap.Risk,
    timeline_feedback: Orbital.ReplanningEvidence.Families.TimelineFeedback.Risk,
    operational_timeline: Orbital.ReplanningEvidence.Families.OperationalTimeline.Risk,
    maneuver_review: Orbital.ReplanningEvidence.Families.ManeuverReview.Risk,
    link_capacity: Orbital.ReplanningEvidence.Families.LinkCapacity.Risk,
    station_calendar: Orbital.ReplanningEvidence.Families.StationCalendar.Risk,
    operational_readiness: Orbital.ReplanningEvidence.Families.OperationalReadiness.Risk,
    provider_counteroffer: Orbital.ReplanningEvidence.Families.ProviderCounteroffer.Risk,
    quality_gate: Orbital.ReplanningEvidence.Families.QualityGate.Risk,
    schema_validation: Orbital.ReplanningEvidence.Families.SchemaValidation.Risk,
    freshness: Orbital.ReplanningEvidence.Families.Freshness.Risk,
    refresh_budget: Orbital.ReplanningEvidence.Families.RefreshBudget.Risk,
    validation_safety_case: Orbital.ReplanningEvidence.Families.ValidationSafetyCase.Risk,
    model_acceptance: Orbital.ReplanningEvidence.Families.ModelAcceptance.Risk,
    timeline_activity_state: Orbital.ReplanningEvidence.Families.TimelineActivityState.Risk,
    timeline_dependency_impact: Orbital.ReplanningEvidence.Families.TimelineDependencyImpact.Risk,
    timeline_activity_precondition:
      Orbital.ReplanningEvidence.Families.TimelineActivityPrecondition.Risk,
    timeline_integrity: Orbital.ReplanningEvidence.Families.TimelineIntegrity.Risk,
    timeline_lifecycle_state: Orbital.ReplanningEvidence.Families.TimelineLifecycleState.Risk,
    timeline_publication: Orbital.ReplanningEvidence.Families.TimelinePublication.Risk,
    timeline_transition_application:
      Orbital.ReplanningEvidence.Families.TimelineTransitionApplication.Risk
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
