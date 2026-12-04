defmodule OrbitalDynamics.CampaignPlanner.GreedyOptimizerContract do
  @moduledoc """
  `optimizer_contract.v1` records for the greedy campaign timeline selector.

  The contract explains how the campaign planner chose its ranked timeline: a
  deterministic, per-scenario greedy selection of non-overlapping activities.
  """

  @model "per_spacecraft_greedy_non_overlapping"
  @preserved_lineage_fields [
    "id",
    "scenario_id",
    "source_window_id",
    "source_window",
    "score_terms"
  ]
  @known_limits [
    :greedy_per_scenario_selection,
    :no_cross_scenario_resource_allocation,
    :no_milp_or_cp_sat_solver,
    :pareto_frontier_summary_not_solver_search,
    :ranking_comparison_not_solver_search,
    :explainable_score_terms_only
  ]

  @doc "Greedy selector model identifier."
  def model, do: @model

  @doc "Candidate fields carried unchanged into selected timelines."
  def preserved_lineage_fields, do: @preserved_lineage_fields

  @doc "Known limits of the optimizer suite, as recorded in contracts."
  def known_limits, do: @known_limits

  @doc """
  Builds the V1 optimizer contract for ranked campaign timelines.
  """
  def build(candidates, ranked_timelines, opts \\ [])
      when is_list(candidates) and is_list(ranked_timelines) do
    selected_activities =
      ranked_timelines
      |> List.first(%{})
      |> Map.get("activities", [])

    %{
      "schema_contract" => "optimizer_contract.v1",
      "id" => Keyword.get(opts, :id, optimizer_contract_id(Keyword.get(opts, :plan_id))),
      "optimizer" => @model,
      "objective" => "maximize weighted observation value and contact value",
      "selection_policy" => "highest_scored_non_overlapping_timeline",
      "candidate_count" => length(candidates),
      "ranked_timeline_count" => length(ranked_timelines),
      "selected_activity_count" => length(selected_activities),
      "selected_activity_ids" => activity_ids(selected_activities),
      "candidate_activity_ids" => activity_ids(candidates),
      "ranked_scenario_ids" => ranked_scenario_ids(ranked_timelines),
      "score_term_keys" => score_term_keys(ranked_timelines),
      "deterministic_ordering" => [
        "candidate score descending",
        "candidate starts_at_s ascending",
        "candidate id ascending",
        "timeline score descending",
        "scenario_id ascending"
      ],
      "preserved_lineage_fields" => @preserved_lineage_fields,
      "constraints" => Keyword.get(opts, :constraints, %{}),
      "scoring_policy" => Keyword.get(opts, :scoring_policy, %{}),
      "known_limits" => Enum.map(@known_limits, &Atom.to_string/1),
      "assumptions" => %{
        "optimizer_family" => "deterministic_greedy_selector",
        "overlap_policy" =>
          "reject candidate when it overlaps a selected activity in the same scenario",
        "selection_scope" => "per_scenario_then_ranked_plan",
        "external_solver" => false
      }
    }
  end

  defp optimizer_contract_id(nil), do: "optimizer_contract:v1"
  defp optimizer_contract_id(plan_id), do: "optimizer_contract:#{plan_id}"

  defp activity_ids(activities) do
    activities
    |> Enum.map(&Map.get(&1, "id"))
    |> Enum.reject(&is_nil/1)
  end

  defp ranked_scenario_ids(timelines) do
    timelines
    |> Enum.map(&Map.get(&1, "scenario_id"))
    |> Enum.reject(&is_nil/1)
  end

  defp score_term_keys(timelines) do
    timelines
    |> Enum.flat_map(fn timeline ->
      timeline
      |> Map.get("score_terms", %{})
      |> Map.keys()
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end
end
