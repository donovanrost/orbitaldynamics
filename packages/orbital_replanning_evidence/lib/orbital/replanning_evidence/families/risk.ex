defmodule Orbital.ReplanningEvidence.Families.Risk do
  @moduledoc """
  The risk stage's registry: the risk indicator rows each family's provenance summary yields.
  Declarations live in the tables `Risk.Declarations` (data-only families) and in
  `Families.<Family>.Risk.declaration/0` (families that derive values with functions); the engine is `Orbital.Lineage.Risk`.

  A declaration is the engine's (`gate`, `rows`) plus `suppressed_by`, an `Orbital.Lineage.Match`
  spec (over `Families.RiskKinds`): the family yields no rows when the branch's own events already
  carry an indicator it matches.
  """

  alias Orbital.CampaignEvidence.Families.{Provenance, RiskKinds}
  alias Orbital.ReplanningEvidence.Families.Risk.Declarations
  alias Orbital.Lineage.{Match, Risk}

  # The order the rows of a candidate source are concatenated in.
  @order [
    :contact_allocation,
    :candidate_diff,
    :timeline_diff,
    :candidate_rejection,
    :contact_filter,
    :command_window,
    :objective_gap,
    :timeline_feedback,
    :operational_timeline,
    :maneuver_review,
    :link_capacity,
    :station_calendar,
    :operational_readiness,
    :provider_counteroffer,
    :quality_gate,
    :schema_validation,
    :freshness,
    :refresh_budget,
    :validation_safety_case,
    :model_acceptance,
    :timeline_activity_state,
    :timeline_dependency_impact,
    :timeline_activity_precondition,
    :timeline_integrity,
    :timeline_lifecycle_state,
    :timeline_publication,
    :timeline_transition_application
  ]

  # Families whose rows derive values with functions keep their own module.
  @modules [
    contact_allocation: Orbital.ReplanningEvidence.Families.ContactAllocation.Risk,
    freshness: Orbital.ReplanningEvidence.Families.Freshness.Risk,
    refresh_budget: Orbital.ReplanningEvidence.Families.RefreshBudget.Risk,
    validation_safety_case: Orbital.ReplanningEvidence.Families.ValidationSafetyCase.Risk,
    timeline_publication: Orbital.ReplanningEvidence.Families.TimelinePublication.Risk
  ]

  @tables Map.new(Declarations.table() ++ Declarations.Timeline.table())

  @doc "The families that yield risk rows, in row order."
  def families, do: @order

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

    Enum.flat_map(@order, fn family ->
      declaration = declaration(family)

      if Enum.any?(event_risks, &Match.holds?(declaration.suppressed_by, &1, table)) do
        []
      else
        Risk.rows(declaration, Provenance.replay(family, candidate_source))
      end
    end)
  end

  def indicators(_candidate_source, _event_risks), do: []

  defp declaration(family) do
    case @tables do
      %{^family => declaration} -> declaration
      _other -> @modules |> Keyword.fetch!(family) |> then(& &1.declaration())
    end
  end
end
