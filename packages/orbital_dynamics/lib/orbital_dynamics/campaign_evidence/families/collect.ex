defmodule OrbitalDynamics.CampaignEvidence.Families.Collect do
  @moduledoc """
  The collect stage's registry: where each upstream report family lives in a candidate refresh
  request, a mission state and a prior plan, and how a value becomes one of its reports.

  The declarations are in `Families.<Family>.Collect.declaration/0` (see
  `Orbital.Lineage.Collect` for the format) and are registered in `@families`. A declaration has
  two parts:

    * `:refresh` - collection from a candidate refresh request
      (`Orbital.Lineage.Collect.reports/3`);
    * `:planner` - collection from a mission state or prior plan: `:report_keys` (keys of whole
      reports), `:summary_keys`, `:keys` (looked up directly and in wrapping artifacts by
      `mission_state_reports/2`), `:order` (`:artifact_major` or `:key_major`) and
      `:summary_embedded` (`%{summary key => keys looked up in wrapping artifacts}`).

  Entries are `{path, report}` everywhere. This module also implements
  `candidate_refresh_source_inputs/1` for every declared family, so it is one of the planner's
  source-input modules.
  """

  alias Orbital.Lineage.{Collect, Profile}
  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  @type family :: atom()

  @doc "The profile of the campaign evidence containers."
  @spec profile() :: Profile.t()
  def profile do
    Profile.new(
      scopes: ["accepted_planning_state", "mission_state"],
      artifact_keys: ["source_result_artifact", "result_artifact"],
      artifact_contract: "result_artifact.v1",
      container_kinds: [
        {"operator_review_package", &package_row?/2},
        {"cadence_import_manifest", &manifest_row?/2}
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

  @doc """
  A `(refresh, inherit_fun) -> entries` adapter for call sites of families that are not
  declared yet and still thread the trust-boundary policy. The policy is the profile's.
  """
  @spec reports_fun(family()) :: (map(), term() -> [Collect.entry()])
  def reports_fun(family), do: fn refresh, _inherit_fun -> refresh_reports(family, refresh) end

  ## Mission state and prior plan

  @doc "Whole reports of `family` in a mission state: directly, then in wrapping artifacts."
  @spec mission_state_reports(family(), term()) :: [Collect.entry()]
  def mission_state_reports(family, mission_state) do
    planner = declaration!(family).planner

    Collect.planner_entries(profile(), mission_state, "mission_state",
      direct: planner.keys,
      embedded: planner.keys,
      order: planner.order
    )
  end

  @doc "The reports stored under one report key of a mission state (directly only)."
  @spec mission_state_reports(family(), term(), String.t()) :: [Collect.entry()]
  def mission_state_reports(family, mission_state, key) do
    direct_only(declaration!(family).planner.report_keys, mission_state, key)
  end

  @doc "Whole reports of `family` in a prior plan (single maps, not lists)."
  @spec prior_plan_reports(family(), term()) :: [Collect.entry()]
  def prior_plan_reports(family, prior_plan) do
    keys = declaration!(family).planner.keys

    Collect.planner_entries(profile(), prior_plan, "prior_plan",
      direct: keys,
      embedded: keys,
      lists: false
    )
  end

  @doc "The summaries of `family` stored under one summary key of a mission state."
  @spec summaries(family(), term(), String.t()) :: [Collect.entry()]
  def summaries(family, mission_state, key) do
    planner = declaration!(family).planner

    case Map.fetch(planner.summary_embedded, key) do
      {:ok, embedded} ->
        Collect.planner_entries(profile(), mission_state, "mission_state",
          direct: [key],
          embedded: embedded
        )

      :error ->
        direct_only(planner.summary_keys, mission_state, key)
    end
  end

  @doc "Every summary of `family` in a mission state, key by key."
  @spec mission_state_summaries(family(), term()) :: [Collect.entry()]
  def mission_state_summaries(family, mission_state),
    do:
      Enum.flat_map(
        declaration!(family).planner.summary_keys,
        &summaries(family, mission_state, &1)
      )

  @doc "Every summary of `family` in a prior plan (single maps, not lists)."
  @spec prior_plan_summaries(family(), term()) :: [Collect.entry()]
  def prior_plan_summaries(family, prior_plan) do
    keys = declaration!(family).planner.summary_keys

    Collect.planner_entries(profile(), prior_plan, "prior_plan",
      direct: keys,
      embedded: keys,
      lists: false
    )
  end

  @doc """
  The candidate refresh source inputs of every declared family in a mission state: one entry per
  report or summary key holding the report, the list of reports, or `nil`.
  """
  @spec candidate_refresh_source_inputs(term()) :: map()
  def candidate_refresh_source_inputs(mission_state) do
    for {family, %{planner: planner}} <- declarations(),
        {key, collect} <-
          Enum.map(
            planner.report_keys,
            &{&1, fn -> mission_state_reports(family, mission_state, &1) end}
          ) ++
            Enum.map(planner.summary_keys, &{&1, fn -> summaries(family, mission_state, &1) end}),
        into: %{} do
      {key, collect.() |> Enum.map(fn {_path, report} -> report end) |> report_or_reports()}
    end
  end

  defp report_or_reports([]), do: nil
  defp report_or_reports([report]), do: report
  defp report_or_reports(reports), do: reports

  defp direct_only(keys, mission_state, key) do
    if key in keys do
      Collect.planner_entries(profile(), mission_state, "mission_state", direct: [key])
    else
      []
    end
  end

  defp declaration!(family), do: Map.fetch!(declarations(), family)

  ## The table

  @families %{
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Collect,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Collect
  }

  @doc "The declarations, by family."
  @spec declarations() :: %{family() => map()}
  def declarations,
    do: Map.new(@families, fn {family, module} -> {family, module.declaration()} end)
end
