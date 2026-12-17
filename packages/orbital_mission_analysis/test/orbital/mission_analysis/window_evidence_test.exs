defmodule Orbital.MissionAnalysis.WindowEvidenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionAnalysis.{ReportData, WindowEvidence}

  test "digests bind the entire projected source window including sample counts" do
    window = %{
      sample_count: 25,
      entry_margin_s: 1.0,
      exit_margin_s: 2,
      endpoint_checks: [%{constraint: :visibility, detail: {nil, true, "é"}}]
    }

    wire =
      window |> ReportData.encode() |> :json.encode() |> IO.iodata_to_binary() |> :json.decode()

    digest = WindowEvidence.digest(window)
    assert Encoding.content_digest(wire) == digest
    refute WindowEvidence.digest(%{window | sample_count: 24}) == digest
    refute WindowEvidence.digest(%{window | entry_margin_s: 1}) == digest

    row = %{"id" => "part", "starts_at_s" => 10, "ends_at_s" => 20, "window_evidence" => window}
    summary = WindowEvidence.summary(row, %{})
    assert WindowEvidence.validate!(summary) == summary
    inline = WindowEvidence.summary(row, %{"part" => "booked"})
    assert WindowEvidence.validate!(inline) == inline

    for invalid <- [
          Map.put(summary, "window_evidence", wire),
          Map.delete(inline, "window_evidence"),
          put_in(inline, ["window_evidence", "sample_count"], 0),
          Map.put(summary, "evidence_sha256", String.duplicate("x", 64))
        ] do
      assert_raise ArgumentError, ~r/invalid window evidence/, fn ->
        WindowEvidence.validate!(invalid)
      end
    end

    refute Map.has_key?(summary, "window_evidence")
    assert summary["evidence_sha256"] == digest
    assert WindowEvidence.resolve(summary) == %{"evidence_sha256" => digest, "on_demand" => true}
  end

  test "only ledger feedback excludes static and incoming refusals from proposals" do
    decision = fn id, reason, attempts ->
      %{
        "opportunity_id" => id,
        "asset_id" => "sat",
        "reason" => reason,
        "attitude_assessment" => %{"attempts" => attempts}
      }
    end

    screen = %{"route_screen" => %{"scope" => "incoming"}}

    decisions = [
      decision.("static", "insufficient_resource_budget", []),
      decision.("screen", "failed", [screen]),
      decision.("mixed", "failed", [screen, %{}]),
      decision.("battery", "failed", [%{"route_screen" => %{"scope" => "resources"}}]),
      decision.("selected", "selected", [])
    ]

    activities = [%{"opportunity_id" => "selected", "asset_id" => "sat"}]

    assert WindowEvidence.dispositions(decisions, activities, true)["sat"] == %{
             "static" => "shortlisted_refused",
             "screen" => "shortlisted_refused",
             "mixed" => "proposed",
             "battery" => "proposed",
             "selected" => "booked"
           }

    assert Enum.frequencies(
             Map.values(WindowEvidence.dispositions(decisions, activities, false)["sat"])
           ) ==
             %{"proposed" => 4, "booked" => 1}
  end
end
