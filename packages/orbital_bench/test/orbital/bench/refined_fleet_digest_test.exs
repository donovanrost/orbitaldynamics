Code.require_file("../../../dev/refined_fleet_digest.exs", __DIR__)

defmodule Orbital.Bench.RefinedFleetDigestTest do
  use ExUnit.Case, async: true

  test "streamed plan is a framed sequence of named tables with work counters omitted" do
    report = %{
      "requests" => [],
      "opportunities" => [%{"id" => "a", "sample_count" => 3}],
      "activities" => [%{"opportunity_evidence" => %{"sample_count" => 7}}],
      "selection_decisions" => [],
      "remaining_resource_budgets" => %{"b" => 0, "a" => 1}
    }

    tables = [
      {"requests", []},
      {"opportunities", [%{"id" => "a"}]},
      {"activities", [%{"opportunity_evidence" => %{}}]},
      {"selection_decisions", []},
      {"remaining_resource_budgets", [{"a", 1}, {"b", 0}]}
    ]

    assert RefinedFleetDigest.plan(report) == Orbital.Artifact.CanonicalTerm.digest!(tables)
  end

  test "streamed report digest matches the portable term digest for both small and large asset maps" do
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

      assert RefinedFleetDigest.physics(report) == Orbital.Artifact.CanonicalTerm.digest!(report)
    end
  end
end
