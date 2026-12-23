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

  alias Orbital.MissionReference.ReferenceMission.Coverage

  defp relay do
    {m, s, _} = fixture()

    s =
      s
      |> put_in(~w(opportunity_search entry_margin_s), 0)
      |> put_in(~w(opportunity_search exit_margin_s), 0)

    # A long hold exhausts the battery. A twenty-second hold with two seconds
    # of overlap leaves enough energy for each member to park.
    s =
      update_in(s, ~w(path_constraints assets), fn ps ->
        Map.new(ps, fn {id, p} -> {id, put_in(p, ~w(modes reflecting power_load_w), 2500)} end)
      end)

    m =
      put_in(
        m,
        ["requests", Access.at(0), "parameters", "site_service", "target", "value"],
        0.00011
      )

    rule = %{
      "kind" => "absolute",
      "starts_at_s" => m["epoch_s"] + 60,
      "ends_at_s" => m["epoch_s"] + 116
    }

    m = Coverage.resolve!(m, 7100, fn _ -> spec(rule) end)
    {m, s}
  end

  defp spec(rule),
    do: %{"rule" => rule, "max_gap_s" => 0, "max_shortfall_s" => 0, "handover_overlap_s" => 2}

  test "three pairs complete acquisition and overlap across a full relay" do
    {m, s} = relay()
    opts = [shared_demand: Coverage.shared(m, 1, true), include_samples: false]
    report = Reference.run!(m, s, opts)
    assert ceilings(m, s, report) == {56, 56}
    assert length(report["activities"]) == 6

    assert %{"met" => true, "coverage_fraction" => 1.0, "gaps" => [], "handovers" => [a, b]} =
             report["site_service"]["south"]

    assert a["overlap_met"] and b["overlap_met"]
    assert report["site_service"]["south"]["surplus_beam_s"] == 34
    assert report["scheduling_search"]["site_search"]["screen_rejections"] == []
    assert :ok == SiteIrradiance.strict(m, report)

    assert_raise ArgumentError, ~r/variable-length coverage/, fn ->
      Orbital.MissionReference.PlanRevision.Snapshot.validate_report!(report)
    end

    # Three seconds of overlap cannot be attested by a two-second relay.
    path = [
      "requests",
      Access.at(0),
      "parameters",
      "site_service",
      "coverage",
      "handover_overlap_s"
    ]

    stricter = put_in(m, path, 3)
    claim = put_in(report, ~w(site_service south coverage handover_overlap_s), 3)
    assert {:error, _} = SiteIrradiance.verify(stricter, claim)

    for bad <- [
          put_in(report, ~w(scheduling_search demand met_count), 0),
          put_in(report, ~w(scheduling_search demand coverage south met), false),
          put_in(report, ~w(scheduling_search demand unmet_s south), 1)
        ] do
      assert {:error, _} = SiteIrradiance.verify(m, bad)

      assert_raise ArgumentError, ~r/replay/, fn ->
        SiteService.verify_ledger!(
          bad["site_service"],
          bad["activities"],
          bad["scheduling_search"]["demand"]
        )
      end
    end

    for changed <- [
          update_in(report, ~w(attitude_planning transitions), &tl/1),
          update_in(report, ~w(attitude_planning transitions), &[hd(&1) | &1]),
          put_in(
            report,
            ["attitude_planning", "transitions", Access.at(0), "from_activity_id"],
            "missing"
          ),
          update_in(report, ["activities", Access.at(2), "starts_at_s"], &(&1 + 3)),
          update_in(report, ["activities"], &tl/1),
          put_in(report, ~w(site_service south met), false),
          put_in(
            report,
            ["site_service", "south", "handovers", Access.at(0), "overlap_met"],
            false
          ),
          update_in(
            report,
            ["attitude_planning", "transitions", Access.at(0), "destination_epoch_s"],
            &(&1 + 1)
          )
        ],
        do: assert({:error, _} = SiteIrradiance.verify(m, changed))

    assert_raise ArgumentError, ~r/global shared/, fn ->
      Reference.run!(m, s, include_samples: false)
    end

    assert_raise ArgumentError, ~r/global planner/, fn ->
      Reference.run!(m, s, shared_demand: Map.put(Coverage.shared(m, 1), :mode, :bounded))
    end
  end

  test "an incoming member without time to settle leaves honest but unmet coverage" do
    {m, s} = relay()
    s = put_in(s, ~w(attitude assets demo-1 settling_s), 200)
    report = Reference.run!(m, s, shared_demand: Coverage.shared(m, 1), include_samples: false)
    refute report["site_service"]["south"]["met"]
    refute Enum.any?(report["activities"], &(&1["asset_id"] == "demo-1"))
    assert report["site_service"]["south"]["shortfall_s"] > 0
    assert :ok == SiteIrradiance.verify(m, report)
    assert {:error, :coverage_unmet} == SiteIrradiance.strict(m, report)
  end

  # Skyfield 1.55 almanac.dark_twilight_day, DE440s verification excerpt,
  # WGS84 at zero height, UTC midnight on 1, 2 and 3 January 2026.
  @twilight [
    {0, 0, 820_497_600, 820_517_842.127, 820_564_185.098},
    {60, -45, 820_497_600, 820_537_531.878, 820_566_118.263},
    {35, 5, 820_584_000, 820_606_809.114, 820_645_681.490},
    {-45, 20, 820_584_000, 820_592_465.882, 820_652_791.075},
    {42, 0, 820_670_400, 820_695_401.108, 820_732_348.184},
    {-32, 55, 820_670_400, 820_673_445.272, 820_727_872.302}
  ]

  test "civil crossings agree with independent apparent Sun times on both sides of midnight" do
    {m, _} = ConstellationScaling.clustered_inputs!(6, 1)

    for {lat, lon, epoch, dawn, dusk} <- @twilight,
        {event, expected} <- [{"dawn", dawn}, {"dusk", dusk}] do
      q =
        hd(m["requests"])
        |> put_in(~w(target latitude_deg), lat)
        |> put_in(~w(target longitude_deg), lon)

      rule = %{
        "kind" => "solar",
        "event" => event,
        "offset_s" => if(event == "dawn", do: -3600, else: 0),
        "duration_s" => 3600
      }

      m =
        Coverage.resolve!(
          %{m | "epoch_s" => epoch, "duration_s" => 86400, "requests" => [q]},
          7100,
          fn _ -> spec(rule) end
        )

      [r] = m["requests"]
      c = r["parameters"]["site_service"]["coverage"]
      assert_in_delta c["anchor"]["time_s"], expected, 10

      assert :ok ==
               Orbital.MissionVerification.PlanValidation.Relay.resolution!(m, r, q["target"], c)
    end
  end

  test "absolute windows keep both twilight bands and dawn clips at the horizon" do
    {m, _} = ConstellationScaling.clustered_inputs!(6, 1)

    q =
      hd(m["requests"])
      |> put_in(~w(target latitude_deg), 0)
      |> put_in(~w(target longitude_deg), 0)

    m = %{m | "requests" => [q], "epoch_s" => 820_497_600, "duration_s" => 86400}

    rule = %{
      "kind" => "absolute",
      "starts_at_s" => m["epoch_s"],
      "ends_at_s" => m["epoch_s"] + 86400
    }

    resolved = Coverage.resolve!(m, 7100, fn _ -> spec(rule) end)
    [r] = resolved["requests"]
    c = r["parameters"]["site_service"]["coverage"]
    assert [_, _] = c["intervals"]

    assert :ok ==
             Orbital.MissionVerification.PlanValidation.Relay.resolution!(
               resolved,
               r,
               q["target"],
               c
             )

    m = %{m | "epoch_s" => 820_517_000, "duration_s" => 1800}
    dawn = %{"kind" => "solar", "event" => "dawn", "offset_s" => -3600, "duration_s" => 3600}
    resolved = Coverage.resolve!(m, 7100, fn _ -> spec(dawn) end)
    [r] = resolved["requests"]
    c = r["parameters"]["site_service"]["coverage"]
    assert [%{"reason" => "outside_horizon", "to" => t}] = c["truncated"]
    assert t == m["epoch_s"]

    assert :ok ==
             Orbital.MissionVerification.PlanValidation.Relay.resolution!(
               resolved,
               r,
               q["target"],
               c
             )

    assert_raise ArgumentError, ~r/invalid coverage interval/, fn ->
      Coverage.resolve!(m, 7100, fn _ -> spec(%{dawn | "event" => "midnight"}) end)
    end
  end

  test "the enclosing shell cuts off late darkness and polar night has no crossing" do
    {m, _} = ConstellationScaling.clustered_inputs!(6, 1)
    m = %{m | "duration_s" => 86400}
    rule = %{"kind" => "solar", "event" => "dusk", "offset_s" => 0, "duration_s" => 18000}

    resolve = fn lat ->
      q =
        hd(m["requests"])
        |> put_in(~w(target latitude_deg), lat)
        |> put_in(~w(target longitude_deg), 0)

      Coverage.resolve!(%{m | "requests" => [q]}, 7100, fn _ -> spec(rule) end)
    end

    assert [%{"reason" => "no_solar_crossing"}] = resolve.(89)["demand_distribution"]["rejected"]
    m = resolve.(0)
    [q] = m["requests"]
    c = q["parameters"]["site_service"]["coverage"]
    assert [%{"reason" => "reflector_shadow", "from" => t}] = c["truncated"]
    assert t == q["ends_at_s"]

    for bad <- [
          update_in(c, ["truncated", Access.at(0), "from"], &(&1 + 1)),
          update_in(c, ["anchor", "time_s"], &(&1 + 1))
        ] do
      assert_raise ArgumentError, fn ->
        Orbital.MissionVerification.PlanValidation.Relay.resolution!(m, q, q["target"], bad)
      end

      assert_raise ArgumentError, fn ->
        Coverage.validate!(
          put_in(m, ["requests", Access.at(0), "parameters", "site_service", "coverage"], bad)
        )
      end
    end
  end

  test "paired solar windows retain separate evidence and exclude the day between them" do
    alias Orbital.MissionVerification.PlanValidation.Relay
    alias Orbital.MissionAnalysis.Scheduling.Coverage, as: Measure
    {m, _} = ConstellationScaling.clustered_inputs!(6, 1)

    q =
      hd(m["requests"])
      |> put_in(~w(target latitude_deg), 0)
      |> put_in(~w(target longitude_deg), 0)

    m = %{m | "epoch_s" => 820_497_600, "duration_s" => 86400, "requests" => [q]}
    dusk = %{"kind" => "solar", "event" => "dusk", "offset_s" => 0, "duration_s" => 3600}
    dawn = %{dusk | "event" => "dawn", "offset_s" => -3600}

    resolve = fn mission, windows ->
      Coverage.resolve!(mission, 7100, fn _ ->
        spec(%{"kind" => "union", "windows" => windows})
      end)
    end

    paired = resolve.(m, [dusk, dawn])
    [r] = paired["requests"]
    c = r["parameters"]["site_service"]["coverage"]

    assert [%{"anchor" => %{"event" => "dusk"}}, %{"anchor" => %{"event" => "dawn"}}] =
             c["windows"]

    assert [[a, b], [x, y]] = c["requested"]
    assert b < x and b - a == 3600 and y - x == 3600
    assert :ok = Relay.resolution!(paired, r, q["target"], c)
    assert 7100 = Coverage.validate!(paired)
    measured = Measure.measure(c, [], 1)

    site =
      Map.merge(measured, %{
        "coverage" => c,
        "spans" => [],
        "service" => %{"kind" => "coverage", "seconds" => measured["effective_s"]}
      })

    ledger = %{
      "coverage" => %{"south" => measured},
      "delivered_s" => %{"south" => 0},
      "credited_s" => %{"south" => 0},
      "unmet_s" => %{"south" => measured["effective_s"]}
    }

    assert Relay.audit!(site, [], ledger, "south", 1) == 0
    pass = %{asset: "a", id: "beam", start: a, origin: a, stop: a + 1, values: {1, 1}}
    assert Measure.measure(c, [pass], 1)["requested_fraction"] == 1 / 7200

    for bad <- [
          update_in(c, ["windows", Access.at(0), "anchor", "time_s"], &(&1 + 1)),
          update_in(c, ["windows", Access.at(1), "requested", Access.at(0)], &(&1 - 1)),
          %{c | "requested" => [[a, y]]},
          %{c | "intervals" => [[a, y]]},
          %{c | "intervals" => [[a, a + 60], [a + 60, b], [x, y]]}
        ] do
      assert_raise ArgumentError, fn -> Relay.resolution!(paired, r, q["target"], bad) end
    end

    assert [%{"reason" => "no_solar_crossing"}] =
             resolve.(%{m | "duration_s" => 43200}, [dusk, dawn])["demand_distribution"][
               "rejected"
             ]

    for offset <- [1800, 3600] do
      overlap = resolve.(m, [%{dusk | "offset_s" => offset}, dusk])
      [r] = overlap["requests"]
      c = r["parameters"]["site_service"]["coverage"]
      assert [[^x, stop]] = c["requested"]
      assert stop == y + offset
      assert :ok = Relay.resolution!(overlap, r, q["target"], c)
    end
  end

  test "a dawn pass can supply light, lose the slew or fall short of the energy target" do
    for {profile, roll, ceiling, credit} <- [
          {"lighting-10", [0, -1, 0], 40, 40},
          {"lighting-10", [0, 0, 1], 40, 0},
          {"pv-100-1h", [0, -1, 0], 0, 0}
        ] do
      {m, s, report} = dawn_pass(profile, roll, 3, 145, 400)
      assert {ceiling, ceiling} == ceilings(m, s, report)
      assert report["site_service"]["site-0"]["covered_s"] == credit
      assert report["attitude_planning"]["planning_status"] == "supported"

      if ceiling > credit do
        assert report["scheduling_search"]["site_search"]["refusals"] == 2

        assert get_in(report, [
                 "selection_decisions",
                 Access.at(0),
                 "attitude_assessment",
                 "attempts",
                 Access.at(0),
                 "reason_code"
               ]) == "path_constraint_violated"
      end
    end
  end

  @tag :integration
  @tag timeout: 120_000
  test "a generated plane holds the dawn window through two handovers" do
    {m, s, report} = dawn_pass("lighting-10", [0, -1, 0], 64, 365, 550)
    assert {260, 260} == ceilings(m, s, report)
    assert :ok == SiteIrradiance.strict(m, report)
    service = report["site_service"]["site-0"]
    assert service["covered_s"] == 260
    assert service["gaps"] == []
    assert [%{"overlap_met" => true}, %{"overlap_met" => true}] = service["handovers"]
    assert report["scheduling_search"]["site_search"]["refusals"] == 0
    assert Enum.map(report["activities"], &(&1["ends_at_s"] - &1["starts_at_s"])) == [97, 92, 75]
  end

  defp dawn_pass(profile, roll, slots, stop, horizon) do
    alias Orbital.MissionReference.IlluminationSizing
    alias ReferenceMission.ServiceProfile

    shell = IlluminationSizing.terminator("dawn", 561, 1, slots, 5, phase: 352)

    {m, s} =
      ConstellationScaling.fleet_day_inputs!(%{"shells" => [shell]}, slots, 1, 1, "all-day")

    m = Map.put(m, "duration_s", horizon)

    s =
      put_in(s, ~w(horizon ends_at_s), m["epoch_s"] + horizon)
      |> put_in(~w(resources max_intervals_per_asset), 10000)
      |> put_in(~w(path_constraints max_samples_per_segment), 10000)
      |> put_in(~w(resources max_evaluations), 1_000_000)
      |> put_in(~w(attitude max_evaluations), 1_000_000)

    side = 200

    m =
      update_in(m, ["assets"], fn assets ->
        Enum.map(assets, fn a ->
          update_in(
            a,
            ~w(payloads illumination),
            &Map.merge(&1, %{
              "mirror_area_m2" => side * side,
              "mirror_max_dimension_m" => side,
              "solar_angular_diameter_deg" => 0.533,
              "atmospheric_transmission" => 0.64
            })
          )
        end)
      end)

    q =
      hd(m["requests"])
      |> put_in(~w(target latitude_deg), 0)
      |> put_in(~w(target longitude_deg), 89)
      |> put_in(~w(parameters minimum_elevation_deg), 45)

    day =
      ServiceProfile.resolve!(%{m | "duration_s" => 86400, "requests" => [q]}, 6970, [
        {profile, 1}
      ])

    full = hd(day["requests"])
    [[l, r] | _] = full["parameters"]["site_service"]["coverage"]["intervals"]
    a = max(l, m["epoch_s"] + 105)
    b = min(r, m["epoch_s"] + stop)
    assert {a, b} == {m["epoch_s"] + 105, m["epoch_s"] + stop}

    q =
      put_in(
        q,
        ["parameters"],
        update_in(full["parameters"], ["site_service"], &Map.delete(&1, "coverage"))
      )

    m =
      Coverage.resolve!(%{m | "requests" => [q]}, 6970, fn _ ->
        %{
          "rule" => %{"kind" => "absolute", "starts_at_s" => a, "ends_at_s" => b},
          "max_gap_s" => :null,
          "max_shortfall_s" => b - a,
          "handover_overlap_s" => 2
        }
      end)

    s =
      Coverage.study(s, m)
      |> put_in(~w(opportunity_search entry_margin_s), 0)
      |> put_in(~w(opportunity_search exit_margin_s), 0)

    s =
      update_in(s, ~w(attitude assets), fn assets ->
        Map.new(assets, fn {id, asset} ->
          {id,
           put_in(asset, ~w(pointing_configurations illumination roll_reference_inertial), roll)}
        end)
      end)

    report = Reference.run!(m, s, shared_demand: Coverage.shared(m, 1), include_samples: false)
    assert :ok == SiteIrradiance.verify(m, report)
    {m, s, report}
  end

  # Replay the relaxation on the planner's own anchor mesh. This independent
  # oracle includes biased beams and avoids the sweep's orbit interpolation.
  defp ceilings(m, s, report) do
    r = s["refinement"]

    {:ok, p} =
      Orbital.MissionReference.ReferenceResolution.prepare(m, s["resolution_level"],
        tracking_lookback_s: r["tracking_lookback_s"],
        time_tolerance_s: r["time_tolerance_s"],
        max_extra_evaluations: r["max_extra_evaluations"]
      )

    [request] = p.requests
    [{_, service}] = Map.to_list(report["site_service"])
    [[a, b]] = service["coverage"]["intervals"]
    target = service["target"]["value"]
    at = p.options[:window_refinement].state_at

    beams =
      for asset <- p.assets do
        {:ok, session, _} =
          Illumination.prepare(request, asset.capabilities[Illumination], p.context)

        windows = Enum.filter(report["opportunities"], &(&1["asset_id"] == asset.id))

        for i <- 0..round(b - a) do
          t = a + i
          {:ok, state} = at.(asset, t)
          {:ok, row} = Illumination.evaluate_raw(state, nil, session)

          eligible =
            Enum.all?(
              row.checks,
              &(&1["passed"] or &1["id"] in ~w(tracking_rate_known maximum_tracking_rate_deg_s))
            )

          value = if eligible, do: row.metrics["region_mean_irradiance_w_m2"], else: 0.0
          discovered = Enum.any?(windows, &(&1["starts_at_s"] <= t and &1["ends_at_s"] >= t))
          {value, if(discovered, do: value, else: 0.0)}
        end
      end

    samples =
      Enum.zip_with(beams, fn xs ->
        {Enum.sum_by(xs, &elem(&1, 0)), Enum.sum_by(xs, &elem(&1, 1))}
      end)

    samples
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.with_index()
    |> Enum.reduce({0, 0}, fn {[{x, l}, {y, r}], i}, {n, k} ->
      lit = not Enum.any?(service["gaps"], &(&1["from"] <= a + i and &1["to"] > a + i))
      assert abs(min(x, y) - target) > 1.0e-12 * target
      if lit, do: assert(min(l, r) >= target and min(x, y) >= target)
      {n + if(min(x, y) >= target, do: 1, else: 0), k + if(min(l, r) >= target, do: 1, else: 0)}
    end)
  end
end
