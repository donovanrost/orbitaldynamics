defmodule Orbital.Campaign.FeasibilityNativeTest do
  use ExUnit.Case, async: true
  alias Orbital.Campaign.FeasibilityReference
  alias Orbital.Campaign.Planner.HardFeasibility.Native

  test "ordinary and dirty batches match independent VM arithmetic with term identity" do
    limit = 9_007_199_254_740_992

    rows =
      for s <- [0, 7.5, 8, limit - 1, limit],
          q <- [8, 10, limit],
          bits <- [false, true],
          completion <- [true, false],
          {a, b} <- [{0, 0.0}, {0.0, 0}, {-0.0, 0.0}, {1, 1.0}] do
        {{a, [{b, b}], a, 0}, {bits, s, q, completion, 1}}
      end

    expected = Enum.map(rows, &FeasibilityReference.evaluate/1)
    assert Native.evaluate(rows) === expected
    assert rows |> Enum.chunk_every(32) |> Enum.flat_map(&Native.evaluate/1) === expected
    tiny = {{0.8, [], 0.8, 0.8}, {false, 1.0, 1.7976931348623157e308, true, 0}}
    assert Native.evaluate([tiny]) === [FeasibilityReference.evaluate(tiny)]
    assert Native.evaluate([{nil, nil}]) == [{nil, nil}]
  end

  test "large traces switch schedulers and retain the earliest limiting value" do
    pairs = List.duplicate({0.8, 0.6}, 2047) ++ [{0.1, 0.5}]
    row = {{0.8, pairs, 0.9, 0.2}, {true, 60_000_000, 10, true, 0.75}}
    assert Native.small([row]) == :dirty

    assert Native.evaluate(List.duplicate(row, 65)) ===
             List.duplicate({{0.1, false}, {7.5, 0.75, true}}, 65)
  end
end
