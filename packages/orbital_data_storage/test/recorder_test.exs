defmodule Orbital.DataStorage.RecorderTest do
  use ExUnit.Case, async: true
  alias Orbital.DataStorage.Recorder

  test "hand-derived flow and saturation cases, including signed zero" do
    for line <- File.stream!("test/fixtures/recorder.txt"), not String.starts_with?(line, "#") do
      values = for field <- String.split(line), do: elem(Float.parse(field), 0)

      {[stored, capacity, generated, limit, offer, tx, read, dt] = inputs, expected} =
        Enum.split(values, 8)

      balance = apply(Recorder, :balance, inputs)

      pieces =
        Recorder.pieces(stored, capacity, min(limit, generated), min(min(offer, tx), read), dt)

      actual = Tuple.to_list(balance) ++ Enum.flat_map(pieces, &Tuple.to_list/1)
      assert :erlang.term_to_binary(actual) == :erlang.term_to_binary(expected), line
    end
  end

  test "atomic volumes and decimal megabytes" do
    assert Recorder.bits(1) == 8_000_000
    assert Recorder.megabytes(4_000_000) == 0.5
    assert Recorder.instant(8, 10, 5, 1) == {10, 3, 1, 2, 0, 0, -2, 1}
    assert Recorder.instant_mb(8, 10, 5, 1) == {10.0, 1.0, 2.0, 0.0}
  end

  test "native series retains every scalar MB round trip and fails the whole batch on error" do
    changes = for i <- 1..2048, do: {rem(i, 11) / 7, rem(i, 13) / 9}

    {expected, _} =
      Enum.map_reduce(changes, 0.1, fn {p, d}, stored ->
        result = Recorder.instant_mb(stored, 10.2, p, d)
        {result, elem(result, 0)}
      end)

    for count <- [0, 1, 256, 257, 2048] do
      assert Recorder.instant_mb_series(0.1, 10.2, Enum.take(changes, count)) ===
               Enum.take(expected, count)
    end

    assert_raise ArgumentError, fn -> Recorder.instant_mb_series(0, 1, [{1, 0}, {-1, 0}]) end

    assert_raise ArithmeticError, fn ->
      Recorder.instant_mb_series(0, 2.0e301, [{2.0e301, 0}, {2.0e301, 2.0e301}])
    end
  end
end
