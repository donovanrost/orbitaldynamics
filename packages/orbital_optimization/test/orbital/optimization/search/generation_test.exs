defmodule Orbital.Optimization.Search.GenerationTest do
  use ExUnit.Case, async: true
  alias Orbital.Optimization.Search.{Grid, Local, Native}
  alias Orbital.Optimization.LocalSearch

  test "VM integer rounding, signed zero and exact mixed comparisons match scalar replay" do
    <<tiny::float>> = <<1::64>>

    for value <- [
          Integer.pow(2, 53) - 1,
          Integer.pow(2, 53) + 1,
          Integer.pow(2, 62) + 1,
          Integer.pow(2, 63) - 1,
          -Integer.pow(2, 63),
          -0.0,
          1.0e16
        ],
        sign <- [-1, 1],
        step <- [1, 1.0, tiny] do
      x = value * sign
      opts = [steps: %{x: step}, bounds: %{x: {x, x}}]
      expected = Local.Reference.neighborhood(%{x: x}, opts)
      actual = Local.neighborhood(%{x: x}, opts)
      assert actual === expected

      assert :erlang.term_to_binary(actual, [:deterministic]) ==
               :erlang.term_to_binary(expected, [:deterministic])
    end

    assert {["x"],
            [
              {1, 0, :decrease, -1, -1, :below_minimum_bound},
              {2, 0, :increase, 1, 1, :alternative_limit}
            ], 1, 1} =
             Native.neighborhood([{"x", 0, 1, {0, 1}}], 1)

    assert_raise ArithmeticError, fn ->
      Local.neighborhood(%{x: 1.7e308}, steps: %{x: 1.0e308}, max_alternatives: 1)
    end
  end

  test "wide inputs and oversized names preserve full integer moves" do
    big = Integer.pow(2, 100)
    name = String.duplicate("a", 8193)

    for {key, value, step, bounds} <- [
          {"x", big, 1, nil},
          {"x", 1, big, nil},
          {"x", 1, 1, {-big, big}},
          {name, 1, 1, nil}
        ] do
      assert :scalar = Native.neighborhood([{key, value, step, bounds}], 17)

      result =
        Local.neighborhood(%{key => value},
          steps: %{key => step},
          bounds: if(bounds, do: %{key => bounds}, else: %{})
        )

      assert Enum.map(result["alternatives"], & &1["parameters"][key]) === [
               value,
               value - step,
               value + step
             ]
    end
  end

  test "all bounded counts, tied parameters and generation gaps survive ranking" do
    seed = Map.new(1..32, &{"p#{&1}", 0})
    steps = Map.new(seed, fn {key, _} -> {key, 1} end)

    for {opts, count} <- [{[], 17}, {[max_alternatives: 1], 1}, {[max_alternatives: 65], 65}] do
      result = Local.neighborhood(seed, [steps: steps] ++ opts)
      assert length(result["alternatives"]) == count
      assert result["truncated_move_count"] == 65 - count

      assert result["rejected_moves"] ==
               Enum.drop(
                 Local.Reference.neighborhood(seed, steps: steps, max_alternatives: 1)[
                   "rejected_moves"
                 ],
                 count - 1
               )
    end

    result =
      LocalSearch.explainable(%{x: 1.0e16, y: 0}, fn _ -> %{score: 1} end,
        steps: %{x: 1.0, y: 1},
        bounds: %{y: {0, 1}}
      )

    assert result["selected_id"] == "local:seed"
    assert Enum.map(result["alternatives"], & &1["generation_index"]) == [0, 1, 2, 4]

    assert [%{"generation_index" => 3, "reason" => "below_minimum_bound"}] =
             result["rejected_moves"]
  end

  test "grid pages cross a row, finish exactly and reject malformed dimensions" do
    assert Grid.tuple_axes?(16_777_215, 1)
    refute Grid.tuple_axes?(16_777_216, 1)
    refute Grid.tuple_axes?(1, 16_777_216)
    assert length(Native.grid(64, 65, 0)) == 512
    assert [{513, 8, 58} | _] = Native.grid(64, 65, 512)
    assert [] = Native.grid(64, 65, 4160)

    for args <- [[0, 1, 0], [1, 0, 0], [1, 1, 2], [Integer.pow(2, 63), 2, 0]] do
      assert_raise ArgumentError, fn -> apply(Native, :grid, args) end
    end

    assert_raise ArgumentError, fn ->
      Native.neighborhood(List.duplicate({"x", 1, 1, nil}, 33), 17)
    end
  end
end
