defmodule Orbital.Resources.EnergyTest do
  use ExUnit.Case, async: true
  alias Orbital.Resources.ResourceStateTrace
  alias ResourceStateTrace.Energy

  test "hand-calculated watt-hour residuals and charge fractions retain signed zeros" do
    for line <- File.stream!("test/fixtures/energy.txt"), not String.starts_with?(line, "#") do
      [initial, capacity, delta | expected] = Enum.map(String.split(line), &String.to_float/1)
      bytes = for field <- expected, into: <<>>, do: <<field::float-native>>
      assert Energy.trace(initial, capacity, <<delta::float-native>>) == bytes
    end
  end

  test "complete traces include ignored generation, simultaneous losses and link limits" do
    for [rows, initial, expected] <- :json.decode(File.read!("test/fixtures/energy_traces.json")) do
      assert ResourceStateTrace.trace(rows, initial) === expected
    end
  end

  test "scheduler boundary, malformed rows and arithmetic failures" do
    for size <- [1, 256, 257, 1024] do
      deltas = :binary.copy(<<1.0::float-native>>, size)
      assert byte_size(Energy.trace(0.0, 3.0, deltas)) == 40 * size
    end

    assert_raise ArgumentError, fn -> Energy.trace(1.0, 0.0, <<0.0::float-native>>) end
    assert_raise ArgumentError, fn -> Energy.trace(0.0, 1.0, <<0>>) end

    assert_raise ArithmeticError, fn ->
      Energy.trace(1.0e308, 1.0e308, <<1.0e308::float-native>>)
    end
  end
end
