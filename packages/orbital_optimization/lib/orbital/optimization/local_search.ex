defmodule Orbital.Optimization.LocalSearch do
  @moduledoc """
  Explainable local search over one deterministic, bounded neighborhood.

  `explainable/3` scores every alternative produced by
  `Orbital.Optimization.Search.Local.neighborhood/2` with a caller-supplied function
  and ranks them. With the `:feasibility` option, an
  `Orbital.Optimization.LocalSearch.Feasibility` implementation decides
  which alternatives may be ranked. This is one inspectable step, not an
  iterative solver.
  """

  alias Orbital.Optimization.Search.Local

  @model "deterministic_bounded_axis_step_local_search"
  @model_limits [
    "numeric_scalar_parameters_only",
    "single_axis_single_step_moves_only",
    "box_bounds_only",
    "one_neighborhood_generation",
    "score_is_sum_of_caller_supplied_terms",
    "caller_must_supply_a_pure_deterministic_score_terms_function",
    "no_constraint_or_feasibility_evaluation_beyond_bounds",
    "no_solver_execution",
    "not_calibrated_from_operational_outcomes"
  ]

  @doc "Model identifier recorded in search results."
  def model, do: @model

  @doc "Declared model limits of search without feasibility evaluation."
  def model_limits, do: @model_limits

  @doc "Ordering applied to scored alternatives."
  def deterministic_ordering,
    do: [:objective_score_by_direction, :generation_index_ascending, :alternative_id_ascending]

  @doc """
  Generates, scores and ranks one bounded local neighborhood.

  `score_terms_fun` receives each alternative's normalized string-keyed
  parameter map and must return a non-empty map of named numeric
  contributions. Their sum is the alternative's score. Alternatives are ranked
  by score in the objective direction, then generation order, then ID.

  Options:

    * `:steps` (required), `:bounds`, `:id_prefix`, `:max_alternatives` — passed
      to `Orbital.Optimization.Search.Local.neighborhood/2`
    * `:objective` — objective name, default `"sum_of_score_terms"`
    * `:objective_direction` — `:maximize` (default) or `:minimize`
    * `:feasibility` — `{module, config}` where `module` implements
      `Orbital.Optimization.LocalSearch.Feasibility`

  Reproducibility requires a pure, deterministic `score_terms_fun`.
  """
  def explainable(seed_parameters, score_terms_fun, opts \\ [])

  def explainable(seed_parameters, score_terms_fun, opts)
      when is_map(seed_parameters) and is_function(score_terms_fun, 1) and is_list(opts) do
    objective = Keyword.get(opts, :objective, "sum_of_score_terms")

    objective_direction =
      normalize_objective_direction!(Keyword.get(opts, :objective_direction, :maximize))

    if not is_binary(objective) or objective == "" do
      raise ArgumentError, "objective must be a non-empty string"
    end

    neighborhood =
      Local.neighborhood(
        seed_parameters,
        Keyword.take(opts, [:steps, :bounds, :id_prefix, :max_alternatives])
      )

    evaluated =
      Enum.map(neighborhood["alternatives"], fn alternative ->
        score_terms = evaluate_score_terms!(score_terms_fun, alternative)

        alternative
        |> Map.put("score_terms", score_terms)
        |> Map.put("score", sum_score_terms(score_terms))
      end)

    case Keyword.fetch(opts, :feasibility) do
      :error ->
        unconstrained_result(evaluated, neighborhood, objective, objective_direction)

      {:ok, {module, config}} when is_atom(module) ->
        state = module.prepare(config, evaluated)

        feasible_result(
          evaluated,
          neighborhood,
          objective,
          objective_direction,
          {module, state}
        )

      {:ok, _feasibility} ->
        raise ArgumentError, "feasibility must be {module, config}"
    end
  end

  def explainable(_seed_parameters, _score_terms_fun, _opts) do
    raise ArgumentError,
          "seed_parameters must be a map, score_terms_fun must have arity 1, and opts must be a keyword list"
  end

  defp unconstrained_result(evaluated, neighborhood, objective, objective_direction) do
    ranked = rank(evaluated, objective_direction)
    selected = List.first(ranked)
    seed = Enum.find(ranked, &(&1["id"] == neighborhood["seed_id"]))
    improvement_from_seed = improvement_from_seed(selected, seed, objective_direction)

    alternatives =
      Enum.map(ranked, fn alternative ->
        alternative
        |> Map.put("score_delta_from_seed", alternative["score"] - seed["score"])
        |> Map.put("selected", alternative["id"] == selected["id"])
        |> Map.put(
          "selection_explanation",
          selection_explanation(alternative, selected, objective_direction)
        )
      end)

    %{
      "model" => @model,
      "objective" => objective,
      "objective_direction" => Atom.to_string(objective_direction),
      "seed_id" => seed["id"],
      "seed_score" => seed["score"],
      "selected_id" => selected["id"],
      "selected_score" => selected["score"],
      "improved" => improvement_from_seed > 0,
      "improvement_from_seed" => improvement_from_seed,
      "evaluated_count" => length(alternatives),
      "alternatives" => alternatives,
      "rejected_moves" => neighborhood["rejected_moves"],
      "neighborhood" => Map.drop(neighborhood, ["alternatives", "rejected_moves"]),
      "deterministic_ordering" => [
        objective_score_order(objective_direction),
        "generation_index ascending",
        "alternative id ascending"
      ],
      "model_limits" => @model_limits,
      "assumptions" => base_assumptions()
    }
  end

  defp feasible_result(
         evaluated,
         neighborhood,
         objective,
         objective_direction,
         {module, state}
       ) do
    mode = module.mode()

    feasibility_evaluated =
      Enum.map(evaluated, &Map.put(&1, "candidate_feasibility", module.evaluate(&1, state)))

    {eligible, infeasible} =
      Enum.split_with(feasibility_evaluated, &eligible?/1)

    ranked = rank(eligible, objective_direction)

    infeasible =
      infeasible
      |> Enum.sort_by(&{&1["generation_index"], &1["id"]})
      |> Enum.map(&Map.put(&1, "rank", nil))

    selected = List.first(ranked)
    alternatives = ranked ++ infeasible
    seed = Enum.find(alternatives, &(&1["id"] == neighborhood["seed_id"]))

    improvement_from_seed =
      if selected && eligible?(seed),
        do: improvement_from_seed(selected, seed, objective_direction),
        else: nil

    alternatives =
      Enum.map(alternatives, fn alternative ->
        alternative
        |> Map.put("score_delta_from_seed", alternative["score"] - seed["score"])
        |> Map.put("selected", not is_nil(selected) and alternative["id"] == selected["id"])
        |> Map.put(
          "selection_explanation",
          feasible_selection_explanation(alternative, selected, objective_direction, mode)
        )
      end)

    eligible_count = length(ranked)
    infeasible_count = length(infeasible)

    %{
      "model" => @model,
      "objective" => objective,
      "objective_direction" => Atom.to_string(objective_direction),
      "seed_id" => seed["id"],
      "seed_score" => seed["score"],
      "selected_id" => if(selected, do: selected["id"], else: nil),
      "selected_score" => if(selected, do: selected["score"], else: nil),
      "improved" => not is_nil(improvement_from_seed) and improvement_from_seed > 0,
      "improvement_from_seed" => improvement_from_seed,
      "evaluated_count" => length(alternatives),
      "eligible_count" => eligible_count,
      "infeasible_count" => infeasible_count,
      "feasibility_mode" => mode,
      "candidate_feasibility_evaluations" =>
        Enum.map(feasibility_evaluated, & &1["candidate_feasibility"]),
      "feasibility_transition" => feasibility_transition(seed, selected),
      "alternatives" => alternatives,
      "rejected_moves" => neighborhood["rejected_moves"],
      "neighborhood" => Map.drop(neighborhood, ["alternatives", "rejected_moves"]),
      "deterministic_ordering" => [
        "#{mode}-feasibility eligible alternatives only",
        objective_score_order(objective_direction),
        "generation_index ascending",
        "alternative id ascending",
        "infeasible alternatives generation_index then id ascending"
      ],
      "model_limits" => module.model_limits(@model_limits),
      "assumptions" =>
        base_assumptions()
        |> Map.put("feasibility_timing", "before_ranking")
        |> Map.merge(module.assumptions(state))
    }
    |> Map.merge(module.result_fields(state, selected, eligible_count, infeasible_count))
  end

  defp base_assumptions do
    %{
      "score_rule" => "sum_of_score_terms",
      "score_terms_function" => "caller_supplied_and_expected_pure",
      "external_solver" => false,
      "iterations" => 1
    }
  end

  defp rank(alternatives, objective_direction) do
    alternatives
    |> Enum.sort_by(&sort_key(&1, objective_direction))
    |> Enum.with_index(1)
    |> Enum.map(fn {alternative, rank} -> Map.put(alternative, "rank", rank) end)
  end

  defp eligible?(alternative), do: get_in(alternative, ["candidate_feasibility", "eligible"])

  defp normalize_objective_direction!(direction) when direction in [:maximize, "maximize"],
    do: :maximize

  defp normalize_objective_direction!(direction) when direction in [:minimize, "minimize"],
    do: :minimize

  defp normalize_objective_direction!(_direction) do
    raise ArgumentError,
          "objective_direction must be :maximize, :minimize, \"maximize\", or \"minimize\""
  end

  defp evaluate_score_terms!(score_terms_fun, alternative) do
    case score_terms_fun.(alternative["parameters"]) do
      score_terms when is_map(score_terms) and map_size(score_terms) > 0 ->
        normalize_score_terms!(score_terms, alternative["id"])

      _invalid ->
        raise ArgumentError,
              "score_terms_fun must return a non-empty numeric map for #{alternative["id"]}"
    end
  end

  defp normalize_score_terms!(score_terms, alternative_id) do
    entries =
      Enum.map(score_terms, fn
        {key, value} when (is_atom(key) or is_binary(key)) and is_number(value) ->
          {normalize_score_term_name!(key, alternative_id), value}

        _entry ->
          raise ArgumentError,
                "score_terms_fun must return named numeric contributions for #{alternative_id}"
      end)

    names = Enum.map(entries, &elem(&1, 0))

    if length(names) != length(Enum.uniq(names)) do
      raise ArgumentError,
            "score_terms_fun returned duplicate names after key normalization for #{alternative_id}"
    end

    Map.new(entries)
  end

  defp normalize_score_term_name!(key, alternative_id) do
    name = to_string(key)

    if Regex.match?(~r/^[A-Za-z][A-Za-z0-9_.-]*\z/, name) do
      name
    else
      raise ArgumentError,
            "score_terms_fun returned an invalid contribution name for #{alternative_id}"
    end
  end

  defp sum_score_terms(score_terms) do
    score_terms
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce(0, fn {_name, value}, score -> score + value end)
  end

  defp objective_score_order(:maximize), do: "objective score descending"
  defp objective_score_order(:minimize), do: "objective score ascending"

  defp sort_key(alternative, :maximize),
    do: {-alternative["score"], alternative["generation_index"], alternative["id"]}

  defp sort_key(alternative, :minimize),
    do: {alternative["score"], alternative["generation_index"], alternative["id"]}

  defp improvement_from_seed(selected, seed, :maximize), do: selected["score"] - seed["score"]
  defp improvement_from_seed(selected, seed, :minimize), do: seed["score"] - selected["score"]

  defp selection_explanation(alternative, selected, objective_direction) do
    cond do
      alternative["id"] == selected["id"] -> "selected_best_score_then_generation_order_then_id"
      alternative["score"] == selected["score"] -> "equal_score_later_generation_order_or_id"
      objective_direction == :maximize -> "lower_score"
      objective_direction == :minimize -> "higher_score"
    end
  end

  defp feasible_selection_explanation(alternative, selected, objective_direction, mode) do
    cond do
      not eligible?(alternative) ->
        "ineligible_#{mode}_feasibility"

      alternative["id"] == selected["id"] ->
        "selected_best_feasible_score_then_generation_order_then_id"

      true ->
        selection_explanation(alternative, selected, objective_direction)
    end
  end

  defp feasibility_transition(_seed, nil), do: nil

  defp feasibility_transition(%{"candidate_feasibility" => %{"eligible" => true}}, _selected),
    do: nil

  defp feasibility_transition(seed, selected) do
    %{
      "schema_contract" => "local_search_feasibility_transition.v1",
      "status" => "seed_ineligible_selected_feasible",
      "from_alternative_id" => seed["id"],
      "to_alternative_id" => selected["id"],
      "score_improvement_comparable" => false,
      "reason" => "seed_is_not_in_the_ranked_feasible_set"
    }
  end
end
