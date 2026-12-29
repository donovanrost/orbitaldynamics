defmodule Orbital.Optimization.RankingReference do
  @moduledoc false

  # Independent snapshot of the original ground arithmetic and ordering.
  def rows(alternatives, direction) do
    rows =
      Enum.map(alternatives, fn row ->
        score =
          row["score_terms"]
          |> Enum.sort_by(&elem(&1, 0))
          |> Enum.reduce(0, fn {_, v}, acc -> acc + v end)

        eligible = Map.get(row, "candidate_feasibility", %{"eligible" => true})["eligible"]
        {row["generation_index"], row["id"], score, eligible}
      end)

    constrained = Map.has_key?(hd(alternatives), "candidate_feasibility")
    {eligible, rejected} = Enum.split_with(rows, &elem(&1, 3))

    ranked =
      Enum.sort_by(eligible, fn {i, id, s, _} ->
        {if(direction == :maximize, do: -s, else: s), i, id}
      end)

    selected = List.first(ranked)
    {_, _, seed, seed_ok} = Enum.find(rows, &(elem(&1, 0) == 0))

    improvement =
      if selected && seed_ok do
        best = elem(selected, 2)
        if direction == :maximize, do: best - seed, else: seed - best
      end

    ordered = ranked ++ Enum.sort_by(rejected, fn {i, id, _, _} -> {i, id} end)

    expected =
      Enum.with_index(ordered, 1)
      |> Enum.map(fn {{_, id, score, ok}, rank} ->
        explanation =
          cond do
            !ok ->
              "ineligible_test_feasibility"

            not constrained and id == elem(selected, 1) ->
              "selected_best_score_then_generation_order_then_id"

            id == elem(selected, 1) ->
              "selected_best_feasible_score_then_generation_order_then_id"

            score == elem(selected, 2) ->
              "equal_score_later_generation_order_or_id"

            direction == :maximize ->
              "lower_score"

            true ->
              "higher_score"
          end

        {id, score, score - seed, if(ok, do: rank), rank == 1 and !!ok, explanation}
      end)

    {expected, improvement}
  end
end
