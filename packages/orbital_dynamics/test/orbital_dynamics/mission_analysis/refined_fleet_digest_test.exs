Code.require_file("../../../dev/refined_fleet_digest.exs", __DIR__)

defmodule OrbitalDynamics.MissionAnalysis.RefinedFleetDigestTest do
  use ExUnit.Case, async: true

  test "streamed report digest matches deterministic ETF for both small and large asset maps" do
    for count <- [0, 1, 32, 33, 120] do
      assets =
        Map.new(Enum.take(1..120, count), fn id ->
          {"satellite-#{id}", %{"levels" => [1, 1.0, :null, true, %{"nested" => "é"}]}}
        end)

      report = %{
        "horizon_coverage" => %{"assets" => assets},
        "resource_feasibility" => :null,
        "transitions" => [],
        "path" => %{1 => :ok, 1.0 => :error}
      }

      expected = :crypto.hash(:sha256, :erlang.term_to_binary(report, [:deterministic]))
      assert RefinedFleetDigest.physics(report) == Base.encode16(expected, case: :lower)
    end
  end
end
