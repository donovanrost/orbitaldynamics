defmodule Orbital.MissionAnalysis.IdleMeshTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Support.SampleMesh

  test "cutting a stationary suffix preserves the original grid and the sample budget" do
    for start <- [-13.8, 0, 820_500_000.125],
        step <- [0.1, 0.25, 1, 1.3, 5],
        duration <- [9.5, 12.0, 13.423],
        offset <- [0, 0.125, 1.3, 2.625, 9.49] do
      stop = start + duration
      from = start + offset
      edges = [start, start + 0.125, from, from, start + 3 * step, stop - 0.01, stop]
      full = Enum.to_list(SampleMesh.epochs(start, stop, step, edges, :path))
      {times, skipped} = SampleMesh.certified_suffix(start, stop, step, edges, from)
      kept = Enum.to_list(times)
      assert kept == Enum.filter(full, fn t -> t <= from or t in edges end)
      assert length(kept) + skipped == length(full)
    end
  end
end
