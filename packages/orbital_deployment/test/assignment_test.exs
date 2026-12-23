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
end
