defmodule OrbitalDynamics.CampaignEvidence.Families.Collect do
  @moduledoc """
  The collect stage's registry: where each upstream report family lives in a candidate refresh
  request, a mission state and a prior plan, and how a value becomes one of its reports.

  The declarations are in `Families.<Family>.Collect.declaration/0` (see
  `Orbital.Lineage.Collect` for the format) and are registered in `@families`. A declaration has
  two parts:

    * `:refresh` - collection from a candidate refresh request
      (`Orbital.Lineage.Collect.reports/3`);
    * `:planner` - collection from a mission state or prior plan: `:keys` (looked up directly and
      in wrapping artifacts by `mission_state_reports/2`), `:report_keys` (the keys of whole
      reports, default `:keys`), `:summary_keys`, `:order` (`:artifact_major` or `:key_major`),
      `:summary_embedded` (`%{summary key => keys looked up in wrapping artifacts}`), `:fallback`
      (keys also searched in wrapping artifacts when not stored directly), `:prior_direct`,
      `:prior_self` and `:prior_lists` (prior plans only) and the
      `Orbital.Lineage.Collect.planner_entries/4` options `:self`, `:suffix`, `:transform`,
      `:inherit`.
    * a family may declare only one of the two parts.

  Entries are `{path, report}` everywhere. This module also implements
  `candidate_refresh_source_inputs/1` for every declared family, so it is one of the planner's
  source-input modules.
  """

  alias Orbital.Lineage.{Collect, Profile}
  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  @families %{
    scheduler_handoff_manifest:
      OrbitalDynamics.CampaignEvidence.Families.SchedulerHandoffManifest.Collect,
    candidate_diff: OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.Collect,
    candidate_rejection: OrbitalDynamics.CampaignEvidence.Families.CandidateRejection.Collect,
    command_window: OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Collect,
    constraint: OrbitalDynamics.CampaignEvidence.Families.Constraint.Collect,
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Collect,
    contact_contention: OrbitalDynamics.CampaignEvidence.Families.ContactContention.Collect,
    contact_contention_resolution:
      OrbitalDynamics.CampaignEvidence.Families.ContactContentionResolution.Collect,
    contact_filter: OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Collect,
    contact_intent: OrbitalDynamics.CampaignEvidence.Families.ContactIntent.Collect,
    contact_intent_summary:
      OrbitalDynamics.CampaignEvidence.Families.ContactIntentSummary.Collect,
    freshness: OrbitalDynamics.CampaignEvidence.Families.Freshness.Collect,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Collect,
    maneuver_review: OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.Collect,
    model_acceptance: OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.Collect,
    objective_satisfaction:
      OrbitalDynamics.CampaignEvidence.Families.ObjectiveSatisfaction.Collect,
    objective_tradeoff: OrbitalDynamics.CampaignEvidence.Families.ObjectiveTradeoff.Collect,
    operational_readiness: OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.Collect,
    operational_readiness_gate_summary:
      OrbitalDynamics.CampaignEvidence.Families.OperationalReadinessGateSummary.Collect,
    operational_timeline: OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.Collect,
    operator_review_package:
      OrbitalDynamics.CampaignEvidence.Families.OperatorReviewPackage.Collect,
    provider_counteroffer: OrbitalDynamics.CampaignEvidence.Families.ProviderCounteroffer.Collect,
    provider_counteroffer_import_readiness:
      OrbitalDynamics.CampaignEvidence.Families.ProviderCounterofferImportReadiness.Collect,
    provider_counteroffer_plan_impact:
      OrbitalDynamics.CampaignEvidence.Families.ProviderCounterofferPlanImpact.Collect,
    quality_gate: OrbitalDynamics.CampaignEvidence.Families.QualityGate.Collect,
    quality_gate_summary: OrbitalDynamics.CampaignEvidence.Families.QualityGateSummary.Collect,
    refresh_budget: OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.Collect,
    resource_filter: OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Collect,
    resource_projection: OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Collect,
    schema_validation: OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.Collect,
    score_term: OrbitalDynamics.CampaignEvidence.Families.ScoreTerm.Collect,
    station_calendar: OrbitalDynamics.CampaignEvidence.Families.StationCalendar.Collect,
    station_reservation: OrbitalDynamics.CampaignEvidence.Families.StationReservation.Collect,
    timeline_activity_lifecycle_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityLifecycleState.Collect,
    timeline_activity_precondition:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.Collect,
    timeline_activity_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityState.Collect,
    timeline_dependency_impact:
      OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.Collect,
    timeline_diff: OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.Collect,
    timeline_feedback: OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.Collect,
    timeline_integrity: OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.Collect,
    timeline_lifecycle_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.Collect,
    timeline_preservation_report:
      OrbitalDynamics.CampaignEvidence.Families.TimelinePreservationReport.Collect,
    timeline_preservation_status:
      OrbitalDynamics.CampaignEvidence.Families.TimelinePreservationStatus.Collect,
    timeline_publication: OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.Collect,
    timeline_transition_application:
      OrbitalDynamics.CampaignEvidence.Families.TimelineTransitionApplication.Collect,
    validation_safety_case: OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.Collect
  }

  @type family :: atom()

  @doc "The profile of the campaign evidence containers."
  @spec profile() :: Profile.t()
  def profile do
    Profile.new(
      scopes: ["accepted_planning_state", "mission_state"],
      artifact_keys: ["source_result_artifact", "result_artifact"],
      artifact_contract: "result_artifact.v2",
      container_kinds: [
        {"operator_review_package", &package_row?/2},
        {"scheduler_handoff_manifest", &manifest_row?/2}
      ],
      inherit: &ResultArtifactTrustBoundary.inherit/2
    )
  end

  defp package_row?(row, review), do: row["review_type"] == review.type

  defp manifest_row?(row, review),
    do: row["source_review_type"] == review.type or row["import_action"] == review.action

  @doc "The families declared in this table."
  @spec families() :: [family()]
  def families, do: declarations() |> Map.keys() |> Enum.sort()

  ## Candidate refresh request

  @doc "The reports of `family` in a candidate refresh request."
  @spec refresh_reports(family(), map()) :: [Collect.entry()]
  def refresh_reports(family, refresh),
    do: Collect.reports(profile(), refresh, declaration!(family).refresh)

  ## Mission state and prior plan

  @doc "`[\"source_<name>\", \"<name>\"]` for each name: the usual pair of keys of a report."
  @spec keys([String.t()]) :: [String.t()]
  def keys(names), do: Enum.flat_map(names, &["source_" <> &1, &1])

  @doc "Whole reports of `family` in a mission state: directly, then in wrapping artifacts."
  @spec mission_state_reports(family(), term()) :: [Collect.entry()]
  def mission_state_reports(family, mission_state) do
    planner = planner!(family)

    Collect.planner_entries(
      profile(),
      mission_state,
      "mission_state",
      [direct: planner.keys, embedded: planner.keys] ++ planner_options(planner)
    )
  end

  @doc "The reports stored under one report key of a mission state (directly only)."
  @spec mission_state_reports(family(), term(), String.t()) :: [Collect.entry()]
  def mission_state_reports(family, mission_state, key) do
    planner = planner!(family)

    if key in planner.report_keys, do: direct_only(mission_state, key, planner), else: []
  end

  @doc "Whole reports of `family` in a prior plan: single maps unless the family declares `:prior_lists`."
  @spec prior_plan_reports(family(), term()) :: [Collect.entry()]
  def prior_plan_reports(family, prior_plan) do
    planner = planner!(family)

    Collect.planner_entries(
      profile(),
      prior_plan,
      "prior_plan",
      [
        direct: Map.get(planner, :prior_direct, planner.keys),
        embedded: planner.keys,
        lists: Map.get(planner, :prior_lists, false)
      ] ++
        prior_options(planner)
    )
  end

  @doc "The reports stored directly under the keys of `family` in a prior plan (single maps)."
  @spec prior_plan_direct_reports(family(), term()) :: [Collect.entry()]
  def prior_plan_direct_reports(family, prior_plan) do
    planner = planner!(family)

    Collect.planner_entries(profile(), prior_plan, "prior_plan",
      direct: planner.keys,
      lists: false
    )
  end

  @doc "The summaries of `family` stored under one summary key of a mission state."
  @spec summaries(family(), term(), String.t()) :: [Collect.entry()]
  def summaries(family, mission_state, key) do
    planner = planner!(family)

    case Map.fetch(planner.summary_embedded, key) do
      {:ok, embedded} ->
        Collect.planner_entries(profile(), mission_state, "mission_state",
          direct: [key],
          embedded: embedded
        )

      :error ->
        if key in planner.summary_keys, do: direct_only(mission_state, key, planner), else: []
    end
  end

  @doc "Every summary of `family` in a mission state, key by key."
  @spec mission_state_summaries(family(), term()) :: [Collect.entry()]
  def mission_state_summaries(family, mission_state),
    do: Enum.flat_map(planner!(family).summary_keys, &summaries(family, mission_state, &1))

  @doc "Every summary of `family` in a prior plan (single maps, not lists)."
  @spec prior_plan_summaries(family(), term()) :: [Collect.entry()]
  def prior_plan_summaries(family, prior_plan) do
    keys = planner!(family).summary_keys

    Collect.planner_entries(profile(), prior_plan, "prior_plan",
      direct: keys,
      embedded: keys,
      lists: false
    )
  end

  @doc """
  The candidate refresh source inputs of every declared family in a mission state: one entry per
  report or summary key holding the report, the list of reports, or `nil`. The keys listed in a
  declaration's `:fallback` are also searched in the wrapping artifacts when they are not
  stored directly.
  """
  @spec candidate_refresh_source_inputs(term()) :: map()
  def candidate_refresh_source_inputs(mission_state) do
    for {family, _module} <- @families,
        planner = planner!(family),
        key <- planner.report_keys ++ planner.summary_keys,
        into: %{} do
      {key,
       family |> source_input(mission_state, key) |> Enum.map(&elem(&1, 1)) |> report_or_reports()}
    end
  end

  defp source_input(family, mission_state, key) do
    planner = planner!(family)

    direct =
      if key in planner.summary_keys,
        do: summaries(family, mission_state, key),
        else: mission_state_reports(family, mission_state, key)

    if direct == [] and key in planner.fallback do
      Collect.planner_entries(profile(), mission_state, "mission_state",
        embedded: planner.keys,
        order: :artifact_major
      )
    else
      direct
    end
  end

  defp report_or_reports([]), do: nil
  defp report_or_reports([report]), do: report
  defp report_or_reports(reports), do: reports

  defp direct_only(mission_state, key, planner),
    do:
      Collect.planner_entries(
        profile(),
        mission_state,
        "mission_state",
        [direct: [key]] ++ planner_options(planner)
      )

  defp planner_options(planner),
    do:
      [order: planner.order] ++
        Enum.reject(
          Map.take(planner, [:self, :suffix, :transform, :inherit, :keep, :list_paths])
          |> Map.to_list(),
          &is_nil(elem(&1, 1))
        )

  defp prior_options(planner) do
    options = planner_options(planner)

    case Map.fetch(planner, :prior_self) do
      {:ok, self} -> Keyword.put(options, :self, self)
      :error -> options
    end
  end

  defp planner!(family) do
    defaults = %{
      keys: [],
      order: :artifact_major,
      summary_keys: [],
      summary_embedded: %{},
      fallback: []
    }

    planner = Map.merge(defaults, Map.get(declaration!(family), :planner, %{}))
    Map.put_new(planner, :report_keys, planner.keys)
  end

  defp declaration!(family), do: Map.fetch!(@families, family).declaration()

  @doc "The declarations, by family."
  @spec declarations() :: %{family() => map()}
  def declarations,
    do: Map.new(@families, fn {family, module} -> {family, module.declaration()} end)
end
