defmodule Orbital.Bench.SiteIrradianceTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.{ConstellationScaling, Attitude.Reference}
  alias Orbital.MissionVerification.PlanValidation.SiteIrradiance
  alias Orbital.MissionAnalysis.Scheduling.SiteService
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.Reflector.Models.Illumination
  alias Illumination.Overlap

  defp fixture do
    {mission, study} = ConstellationScaling.clustered_inputs!(6, 1)
    # A compact train with independent budgets and identical attitude limits.
    assets =
      Enum.with_index(mission["assets"], fn asset, i ->
        %{
          hd(mission["assets"])
          | "id" => asset["id"],
            "initial_argument_of_latitude_deg" => 356.0 + i * 0.01
        }
        |> put_in(["payloads", "illumination", "beam_pointing_bias_deg"], 0.26)
      end)

    mission =
      %{mission | "assets" => assets}
      |> put_in(
        ["requests", Access.at(0), "parameters", "site_service", "region", "radius_km"],
        3.0
      )
      |> put_in(
        ["requests", Access.at(0), "parameters", "site_service", "target", "value"],
        0.0003
      )

    study =
      Enum.reduce(
        [
          ~w(attitude assets),
          ~w(path_constraints assets),
          ~w(resources assets),
          ~w(horizon terminals)
        ],
        study,
        fn path, s ->
          update_in(s, path, fn items ->
            Map.new(items, fn {id, _} -> {id, items["demo-1"]} end)
          end)
        end
      )

    shared = %{
      sites: %{
        "south" => %{"service" => %{"kind" => "time_at_target", "seconds" => 20}, "priority" => 1}
      },
      workers: 1,
      site_change_s: 2
    }

    {mission, study, shared}
  end

  test "the joint plan lights a partially covered disk that no member can serve alone" do
    {m, s, shared} = fixture()
    report = Reference.run!(m, s, shared_demand: shared, include_samples: false)
    assert report["attitude_planning"]["planning_status"] == "supported"
    assert :ok == SiteIrradiance.verify(m, report)

    assert %{"credited_s" => 20.0, "minimum" => +0.0, "spans" => [span]} =
             report["site_service"]["south"]

    assert length(span["contributors"]) == 4
    assert length(span["times_s"]) == 21
    assert Enum.min(span["sums"]) >= 0.0003
    for c <- span["contributors"], do: assert(Enum.max(c["values"]) < 0.0003)
    assert Reference.run!(m, s, include_samples: false)["activities"] == []
    assert {:error, _} = SiteIrradiance.verify(m, Map.update!(report, "activities", &tl/1))

    reduced =
      put_in(
        report,
        [
          "site_service",
          "south",
          "spans",
          Access.at(0),
          "contributors",
          Access.at(0),
          "inputs",
          Access.at(0),
          Access.at(2)
        ],
        0
      )

    assert {:error, _} = SiteIrradiance.verify(m, reduced)

    assert {:error, _} =
             SiteIrradiance.verify(m, put_in(report, ["site_service", "south", "credited_s"], 40))
  end

  test "fresh engine replay rejects missing or weakened beams and checks the entire request" do
    {m, s, shared} = fixture()
    report = Reference.run!(m, s, shared_demand: shared, include_samples: false)
    [row | rest] = report["activities"]
    %{assets: assets, requests: [r], context: scene} = ReferenceMission.prepare!(m)
    assert {:error, :outside_trajectory} = SiteService.interpolate(hd(assets), -1.0)
    assert {:error, :outside_trajectory} = SiteService.interpolate(hd(assets), 1.0e12)
    ts = SiteService.times(r.starts_at_s, r.ends_at_s)

    sessions =
      Map.new(assets, fn asset ->
        {:ok, session, _} = Illumination.prepare(r, asset.capabilities[Illumination], scene)
        samples = SiteService.samples(r, asset, session, ts, &SiteService.interpolate/2)
        assert Enum.all?(samples, fn {v, _} -> v < 0.0003 end)
        {{asset.id, r.id}, session}
      end)

    replay = fn bookings, ss ->
      SiteService.report([r], bookings, assets, ss, shared, &SiteService.interpolate/2)
    end

    assert replay.(report["activities"], sessions)["south"]["credited_s"] == 20
    assert_raise ArgumentError, ~r/shortfall/, fn -> replay.(rest, sessions) end
    weak = put_in(sessions, [{row["asset_id"], r.id}, :reflectivity], 0.001)
    assert_raise ArgumentError, ~r/shortfall/, fn -> replay.(report["activities"], weak) end

    assert_raise ArgumentError, ~r/committed demand/, fn ->
      SiteService.verify_ledger!(replay.([], sessions), [], report["scheduling_search"]["demand"])
    end
  end

  test "fractional endpoints and fractional quotas count only once" do
    assert SiteService.times(3.5, 6.25) == [3.5, 4.5, 5.5, 6.25]
    {m, s, shared} = fixture()
    shared = put_in(shared, [:sites, "south", "service", "seconds"], 10.5)
    report = Reference.run!(m, s, shared_demand: shared, include_samples: false)
    assert %{"time_at_target_s" => 20.0, "credited_s" => 10.5} = report["site_service"]["south"]
    assert :ok == SiteIrradiance.verify(m, report)
  end

  test "conflicting site declarations and ambiguous quota units are invalid" do
    {m, _, shared} = fixture()
    %{requests: [r]} = ReferenceMission.prepare!(m)
    changed = put_in(r.parameters["site_service"]["target"]["value"], 0.1)

    assert_raise ArgumentError, ~r/inconsistent/, fn ->
      SiteService.validate!([r, changed], shared)
    end

    assert_raise ArgumentError, ~r/time_at_target/, fn ->
      SiteService.validate!([r], put_in(shared, [:sites, "south", "demand_s"], 10))
    end

    assert_raise ArgumentError, ~r/region_mean/, fn ->
      Illumination.site_service(put_in(r.parameters["site_service"]["target"]["unit"], "lux"))
    end
  end

  test "a refused asset is replaced and an incomplete set consumes no tokens" do
    {m, s, shared} = fixture()
    s = put_in(s, ["attitude", "assets", "demo-6", "max_rate_deg_s"], 0.0001)
    report = Reference.run!(m, s, shared_demand: shared, include_samples: false)
    assert length(report["activities"]) == 4
    refute Enum.any?(report["activities"], &(&1["asset_id"] == "demo-6"))
    assert report["scheduling_search"]["site_search"]["refusals"] > 0
    assert report["scheduling_search"]["site_search"]["committed_by_size"] == %{"4" => 1}
    refused = Enum.find(report["selection_decisions"], &(&1["asset_id"] == "demo-6"))
    refute refused["reason"] in ["selected", "outside_shared_demand_route"]

    m =
      put_in(
        m,
        ["requests", Access.at(0), "parameters", "site_service", "target", "value"],
        0.0005
      )

    m = put_in(m, ["requests", Access.at(0), "ends_at_s"], 820_497_681)
    # Refuse the weakest member last so accepted members really are staged.
    s = put_in(s, ["attitude", "assets", "demo-6"], s["attitude"]["assets"]["demo-2"])
    s = put_in(s, ["attitude", "assets", "demo-1", "max_rate_deg_s"], 0.0001)
    empty = Reference.run!(m, s, shared_demand: shared, include_samples: false)
    assert empty["activities"] == []
    assert Enum.any?(empty["selection_decisions"], &(&1["reason"] == "site_set_incomplete"))
    stats = empty["scheduling_search"]["site_search"]
    assert stats["rolled_back_sets"] > 0
    assert stats["cells_visited"] >= stats["first_sample_passes"]
    assert stats["physical_trials"] > stats["refusals"]

    assert Enum.all?(empty["remaining_resource_budgets"], fn {_, b} ->
             b["observation_tokens"] == 1
           end)

    assert empty["site_service"]["south"]["credited_s"] == 0
  end

  test "perpendicular numerical chords agree at grazing, containment and low elevation" do
    for {a, b} <- [{1.0, 1.0}, {0.15, 1.0}, {1.0, 0.15}, {1.0, 0.01}, {0.01, 1.0}],
        r <- [0.05, 0.5, 1.0, 2.0],
        d <- [0.0, 0.01, 0.1, 0.4, 0.9, a + r - 1.0e-6, a + r, 3.0] do
      assert_in_delta Overlap.fraction(a, b, r, d), SiteIrradiance.fraction(a, b, r, d), 1.0e-8
    end
  end
end
