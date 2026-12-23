defmodule Orbital.Bench.PlanValidation.ContactsTest do
  use ExUnit.Case, async: true

  alias Orbital.MissionReference.{
    Attitude.Reference,
    ContactStudy,
    ContactReplay,
    PlanRevision.Snapshot,
    TransceiverStudy
  }

  alias Orbital.MissionVerification.PlanValidation.{Checker, Contacts}

  defp study(kind) do
    spk = File.read!("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")
    {mission, study} = ContactStudy.inputs!(spk, kind)
    opts = TransceiverStudy.options(mission) |> Keyword.delete(:verification_sink)
    report = Reference.run!(mission, study, opts)
    inputs = %{"mission" => mission, "study" => study, "service_unavailable_asset_ids" => []}
    assert report["attitude_planning"]["planning_status"] == "supported"
    assert :ok = ContactReplay.verify!(mission, study, report)
    budget = Orbital.MissionReference.Resource.DataBudget.build(study, report)
    assert :ok = Orbital.MissionVerification.PlanValidation.Budget.verify(inputs, report, budget)
    result = Checker.snapshot(Snapshot.new!(inputs, report))
    assert result["status"] == "passed", inspect(result["issues"])
    {inputs, report}
  end

  setup_all do
    {inputs, report} = study(:geo)
    %{inputs: inputs, report: report}
  end

  @tag timeout: 120_000
  test "two lanes serve four numerical spacecraft over daily and half-day periods", %{report: r} do
    ledger = r["contact_allocation"]
    assert map_size(r["trajectory_providers"]) == 4
    assert ledger["terminals"]["gateway"]["peak_occupancy"] == 2
    assert ledger["terminals"]["gateway"]["playback_bit"] == 225_000_000
    assert length(ledger["demands"]["request-1"]["periods"]) == 2
    assert Enum.all?(ledger["demands"], fn {_, d} -> d["met"] end)
    assert Enum.all?(ledger["sessions"], &(&1["min_margin_db"] > 0))
  end

  @tag timeout: 120_000
  test "one shared gateway cuts the continuous reservation before a higher priority pass" do
    {i, r} = study(:mixed)
    [geo, leo, resume | _] = r["contact_allocation"]["sessions"]
    assert geo["asset_id"] == resume["asset_id"]
    assert leo["asset_id"] == "demo-1"
    assert leo["starts_at_s"] == i["mission"]["epoch_s"] + 718
    assert geo["ends_at_s"] == leo["starts_at_s"] - 10 - 20
    assert geo["teardown_to_s"] == leo["setup_from_s"]
    assert Enum.all?(r["contact_allocation"]["demands"], fn {_, d} -> d["met"] end)
  end

  @tag timeout: 120_000
  test "630 available seconds with a 30 second turnaround carry 600 seconds of data" do
    {_, r} = study(:saturated)
    ledger = r["contact_allocation"]
    assert ledger["terminals"]["gateway"]["allocated_s"] == 600
    assert Enum.sum_by(ledger["demands"], fn {_, d} -> d["unmet"] end) == 150_000_000
  end

  test "independent audit rejects changed lanes, occupancy, clocks, geometry, delivery and verdicts",
       %{inputs: i, report: r} do
    session = ["contact_allocation", "sessions", Access.at(0)]

    for {path, value} <- [
          {["lane"], 2},
          {["lane"], 3},
          {["setup_from_s"], i["mission"]["epoch_s"] + 1},
          {["teardown_to_s"], i["mission"]["epoch_s"] + 499},
          {["volume_bit"], 1.0e12},
          {["rate_bit_s"], 500_000},
          {["samples", Access.at(1), "position_km"], [-42164, 0, 0]},
          {["samples", Access.at(1), "margin_db"], -1},
          {["samples", Access.at(1), "epoch_s"], 0},
          {["min_margin_db"], 999}
        ] do
      assert {:error, _} = Contacts.verify(i, put_in(r, session ++ path, value))
    end

    assert {:error, _} =
             Contacts.verify(i, put_in(r, ~w(contact_allocation demands request-1 met), false))

    assert {:error, _} =
             Contacts.verify(
               i,
               put_in(r, ~w(contact_allocation terminals gateway peak_occupancy), 1)
             )

    assert {:error, _} = Contacts.verify(i, put_in(r, ~w(contact_allocation sessions), []))

    for {key, value} <- [
          {"min_session_s", 181},
          {"max_session_s", 179},
          {"min_gap_s", 43000},
          {"max_gap_s", 10}
        ] do
      assert {:error, _} =
               Contacts.verify(
                 put_in(i, ~w(study contact_plan demands request-1) ++ [key], value),
                 r
               )
    end

    for {key, value} <- [{"terminal_g_over_t_db_k", -100}, {"minimum_elevation_deg", 89}] do
      changed = put_in(i, ["mission", "requests", Access.at(0), "parameters", key], value)
      assert {:error, _} = Contacts.verify(changed, r)
    end

    # The envelope digest is recomputed, so only the independent audit can catch this.
    bad_state = put_in(r, session ++ ["samples", Access.at(1), "position_km"], [42164, 0, 0])

    assert_raise ArgumentError, ~r/differs from trajectory/, fn ->
      ContactReplay.verify!(i["mission"], i["study"], bad_state)
    end

    forged = put_in(r, session ++ ["lane"], 2)
    result = Checker.snapshot(Snapshot.new!(i, forged))
    assert Enum.any?(result["issues"], &(&1["code"] == "contact_allocation"))
  end
end
