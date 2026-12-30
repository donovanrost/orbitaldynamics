defmodule Orbital.MissionAnalysis.TimelineTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{TimelineCase, Resource.DataStorage}

  test "mission capacity is bounded before conversion" do
    assert_raise ArgumentError, fn ->
      DataStorage.prepare(nil, nil, TimelineCase.config(9_007_199_254_740_993))
    end
  end

  test "hand integrated recorder intervals" do
    for line <- File.stream!("test/fixtures/timeline.txt"), not String.starts_with?(line, "#") do
      [c, i, w, r, a, b, g, t, d, fill, written, down, delivered, loss, unused, margin] =
        Enum.map(String.split(line), &:json.decode/1)

      {:ok, s, _} = DataStorage.prepare(nil, nil, TimelineCase.config(c, i, w, r))
      input = %{epoch_s: a, phase: "activity", mode: TimelineCase.mode(g, t, d)}
      {:ok, state, result} = DataStorage.step(DataStorage.initial(s), input, b - a, s)

      assert [
               state["stored_bit"],
               state["written_bit"],
               state["downlinked_bit"],
               state["delivered_bit"] || 0,
               state["lost_bit"],
               state["unused_downlink_bit"]
             ] == [fill, written, down, delivered, loss, unused]

      assert Enum.find(result.checks, &(&1.id == "data_storage_capacity")).margin == margin
    end
  end

  test "frozen scalar histories preserve exact terms, digests and callback counts" do
    frozen = File.read!("test/fixtures/timeline.json") |> :json.decode()
    assert TimelineCase.corpus() |> Enum.map(&TimelineCase.freeze/1) === frozen
  end
end
