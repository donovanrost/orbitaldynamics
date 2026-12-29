defmodule Orbital.Bench.ObservationEpochTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.Epoch

  @second 1_000_000_000
  @min -9_223_372_036_854_775_808
  @max 9_223_372_036_854_775_807

  test "signed GPS tape words have an exact split coordinate on the nanosecond grid" do
    for ns <- [@min, -1_500_000_001, -1, 0, 1, 820_929_618_000_000_000, @max] do
      gps = Epoch.new!(Integer.floor_div(ns, @second), Integer.mod(ns, @second) * 1_000_000, :gps)
      assert Epoch.new!(0, ns * 1_000_000, :gps) == gps
      assert word(gps) == <<ns::little-signed-64>>
    end

    assert word(Epoch.new!(-1, 999_999_999_999_999, :gps)) == :inexact
    assert word(Epoch.new!(0, 1, :gps)) == :inexact

    for n <- [@min - 1, @max + 1],
        do: assert(word(Epoch.new!(0, n * 1_000_000, :gps)) == :overflow)
  end

  # Characterize representability without widening the whole-second fixture loaders.
  defp word(%Epoch{scale: :gps, seconds: s, femtoseconds: fs}) do
    n = s * @second + div(fs, 1_000_000)

    cond do
      rem(fs, 1_000_000) != 0 -> :inexact
      n not in @min..@max -> :overflow
      true -> <<n::little-signed-64>>
    end
  end
end
