defmodule Orbital.Deployment.AssignmentTest do
  use ExUnit.Case, async: true
  alias Orbital.Deployment.Assignment
  defp permutations([]), do: [[]]

  defp permutations(xs),
    do: for(x <- xs, rest <- permutations(List.delete(xs, x)), do: [x | rest])

  test "both objectives and sparse window feasibility agree with enumeration" do
    :rand.seed(:exsss, {17, 24, 51})

    for n <- 1..7 do
      choices = permutations(Enum.to_list(0..(n - 1)))

      for _ <- 1..6 do
        rows = for _ <- 1..n, do: for(_ <- 1..n, do: Enum.random([nil, nil, 0, 1, 2, 4, 7, 10]))

        for {objective, f} <- [sum: &Enum.sum/1, max: &Enum.max/1] do
          cost = fn
            nil ->
              nil

            cols ->
              costs = Enum.zip_with(rows, cols, &Enum.at/2)
              if nil not in costs, do: f.(costs)
          end

          assert cost.(Assignment.solve(rows, objective)) == Enum.min(Enum.map(choices, cost))
        end

        assert !!Assignment.match(rows, 2) ==
                 Enum.any?(choices, fn cols ->
                   Enum.all?(Enum.zip_with(rows, cols, &Enum.at/2), &(&1 <= 2))
                 end)
      end
    end
  end

  test "minimum propellant among all fastest assignments and heights" do
    alias Orbital.Deployment.{Input, Drift}

    input =
      DeploymentCases.input("propulsive", [1, 4, 40])
      |> Map.merge(%{"objective" => "time", "drag" => false})

    c = Input.prepare(input, []) |> Map.put(:table, nil)
    arcs = Drift.prepare(c)
    t = List.last(c.times)
    rows = for k <- 0..3, do: Drift.matrix(c, Enum.map(arcs, &[Enum.at(&1, k)]), t)
    score = fn plans -> {Enum.max_by(plans, & &1.t).t, Enum.sum_by(plans, & &1.dv)} end

    costs =
      for [a, b, d] <- permutations([0, 1, 2]),
          x <- rows,
          y <- rows,
          z <- rows,
          plans = [Enum.at(hd(x), a), Enum.at(Enum.at(y, 1), b), Enum.at(List.last(z), d)],
          nil not in plans,
          do: score.(plans)

    best = Drift.plan(c, arcs, t)
    assert score.(best) == Enum.min(costs)
    assert elem(score.(best), 1) < elem(score.(Drift.solve(Drift.matrix(c, arcs, t), c)), 1)
  end
end
