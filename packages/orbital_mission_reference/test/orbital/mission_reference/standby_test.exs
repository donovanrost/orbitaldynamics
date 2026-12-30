defmodule Orbital.MissionReference.StandbyTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionAnalysis.Path.Clearance
  alias Orbital.MissionAnalysis.{Admission, Attitude.Evaluator}

  alias Orbital.MissionReference.{
    Attitude.Reference,
    ConstellationScaling
  }

  defp inputs do
    {m, s} = ConstellationScaling.clustered_inputs!(6)

    s =
      Enum.reduce(m["assets"], s, fn a, s ->
        id = a["id"]
        q = s["horizon"]["terminals"][id]["quaternion_wxyz"]

        wait = %{
          "hold_mode" => "standby",
          "switch_mode" => "maneuver",
          "initial_mode" => "standby",
          "entry_s" => 5,
          "exit_s" => 5,
          "minimum_dwell_s" => 5,
          "park_minimum_dwell_s" => 5,
          "park_quaternion_wxyz" => q
        }

        s
        |> put_in(["attitude", "assets", id, "wait_policy"], wait)
        |> put_in(
          ["path_constraints", "assets", id, "modes", "standby", "optical_behavior"],
          "blocked_by_assumption"
        )
      end)

    budget = %Admission{
      workers: 2,
      spacecraft_work: 3_000_000,
      batch_work: 3_000_000,
      result_bytes: 33_554_432,
      retained_bytes: 268_435_456,
      spool_bytes: 536_870_912,
      opportunity_spool_bytes: 536_870_912,
      replay_evaluations: 200_000_000,
      output_bytes: 4_294_967_296
    }

    opts = [
      admission: budget,
      discovery_sink: :summary,
      verification_sink: :compact_replay,
      refined_screen: true,
      include_samples: false,
      idle_battery_bounds: true,
      limb_intervals: true,
      interval_checks: ["reflected_beam"],
      anchor_step_s: 30
    ]

    {m, s, opts}
  end

  test "ordered feedback preserves the screened schedule and independent verdicts across worker counts" do
    {m, s, opts} = inputs()

    sites =
      Map.new(
        m["requests"],
        &{&1["target"]["id"],
         %{"service" => %{"kind" => "time_at_target", "seconds" => 40}, "priority" => 1}}
      )

    run = fn workers, screens ->
      shared = %{
        sites: sites,
        workers: workers,
        site_change_s: 2,
        route_screens: screens
      }

      options =
        opts
        |> Keyword.put(:shared_demand, shared)
        |> Keyword.update!(:admission, &%{&1 | workers: workers})

      report = Reference.run!(m, s, options)
      assert report["scheduling_search"]["ledger_feedback"]
      assert report["activities"] != []
      assert length(report["selection_decisions"]) == length(report["opportunities"])
      att = report["attitude_planning"]
      assert att["planning_status"] == "supported"

      {report["activities"],
       Enum.map(report["selection_decisions"], &Map.take(&1, ~w(opportunity_id reason))),
       att["horizon_coverage"], att["resource_feasibility"]["assets"]}
    end

    assert run.(1, false) == run.(3, true)
  end

  test "global feedback settles every booked reference battery identically across worker counts" do
    {mission, study, opts} = inputs()

    sites =
      Map.new(
        mission["requests"],
        &{&1["target"]["id"],
         %{"service" => %{"kind" => "time_at_target", "seconds" => 40}, "priority" => 1}}
      )

    run = fn workers ->
      shared = %{sites: sites, workers: workers, site_change_s: 2}
      budget = %{opts[:admission] | workers: workers}

      {{:ok, report, timings}, stages} =
        Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
          Reference.run_profiled(
            mission,
            study,
            Keyword.merge(opts, admission: budget, shared_demand: shared)
          )
        end)

      booked = report["activities"] |> Enum.map(& &1["asset_id"]) |> Enum.uniq() |> length()
      assert booked > 0

      if workers > 1 do
        assert stages["booked_gate_enabled"] == 1, inspect(stages)
        assert stages["booked_completed"] == booked
      end

      {report["attitude_planning"], report["activities"], report["selection_decisions"],
       timings["replay_evaluations"]}
    end

    serial = run.(1)
    for workers <- [2, 4], do: assert(run.(workers) === serial)
  end

  test "idle proofs settle in order and an inconclusive battery takes serial replay" do
    {mission, study, opts} = inputs()

    sites =
      Map.new(
        mission["requests"],
        &{&1["target"]["id"],
         %{"service" => %{"kind" => "time_at_target", "seconds" => 0}, "priority" => 1}}
      )

    study =
      put_in(
        study,
        [
          "resources",
          "assets",
          "demo-2",
          Access.at(0),
          "configuration",
          "generation",
          "panels",
          Access.at(0),
          "area_m2"
        ],
        :null
      )

    run = fn workers, limit ->
      shared = %{sites: sites, workers: workers, site_change_s: 2}
      budget = %{opts[:admission] | workers: workers, replay_evaluations: limit}

      Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
        Reference.run_profiled(
          mission,
          study,
          Keyword.merge(opts, admission: budget, shared_demand: shared)
        )
      end)
    end

    {{:ok, serial, times}, _} = run.(1, 200_000_000)
    cost = times["replay_evaluations"]
    {{:ok, parallel, settled}, stages} = run.(3, cost)
    assert serial["activities"] == []
    assert serial["attitude_planning"] === parallel["attitude_planning"]
    assert settled["replay_evaluations"] == cost
    assert stages["resource_peak_tasks"] == 3
    assert stages["resource_peak_buffer_bytes"] > 0
    assert stages["worker_idle_reserve_certificate_count"] > 0
    assert stages["idle_serial_fallbacks"] > 0

    for workers <- [1, 3] do
      assert {{:error, {:admission_rejected, %{stage: :replay, required: ^cost}}}, _} =
               run.(workers, cost - 1)
    end
  end

  test "compact planning certifies the dwell and bounds every selected timeline before independent replay" do
    {m, s, opts} = inputs()
    fast = Reference.run!(m, s, opts)
    full = Reference.run!(m, s, [standby_bounds: false] ++ opts)
    assert fast["activities"] == full["activities"]
    assert length(fast["activities"]) == 6

    decisions = fn rep ->
      Enum.map(rep["selection_decisions"], &Map.take(&1, ~w(asset_id opportunity_id reason)))
    end

    assert decisions.(fast) == decisions.(full)
    att = fast["attitude_planning"]
    assert att["planning_status"] == "supported"
    assert map_size(att["standby_certificates"]) == 6

    for {_, proof} <- att["standby_certificates"] do
      assert proof["method"] == "fixed_inertial_enclosure"
      assert proof["rules"]["limb_axis"]["lower_clearance_deg"] > 0
    end

    for d <- fast["selection_decisions"], d["reason"] == "selected" do
      id = d["asset_id"]
      attempt = List.last(d["attitude_assessment"]["attempts"])
      [model] = attempt["resource_checks"]["models"]

      assert %{"method" => "phase_energy_lower_bound"} = model["reserve_certificate"]
      refute Map.has_key?(model["reserve_certificate"], "phase_bounds")
      phases = att["standby_certificates"][id]["energy"]["phase_bounds"]

      assert Enum.any?(phases, &(&1["phase"] == "activity"))

      assert Enum.all?(Enum.chunk_every(phases, 2, 1, :discard), fn [a, b] ->
               a["ends_at_s"] == b["starts_at_s"] and
                 a["end_lower_energy_wh"] == b["start_lower_energy_wh"]
             end)

      [final] = att["resource_feasibility"]["assets"][id]["models"]
      assert final["levels"] != []

      for level <- final["levels"] do
        assert model["reserve_certificate"]["lower_energy_wh"] <=
                 level["state_extrema"]["energy_wh"]["min"]
      end
    end

    assert att["horizon_coverage"] == full["attitude_planning"]["horizon_coverage"]

    assert att["resource_feasibility"]["assets"] ==
             full["attitude_planning"]["resource_feasibility"]["assets"]
  end

  test "saved acquisition clocks bypass fresh standby certificates" do
    {mission, study, opts} = inputs()
    full = Reference.run!(mission, study, [standby_bounds: false] ++ opts)

    source = %{
      "payload" => %{"inputs" => %{"mission" => mission, "study" => study}, "report" => full}
    }

    records = Orbital.MissionReference.PlanRevision.MotionHistory.records(source)
    revised = Map.put(study, "saved_motion", %{"assets" => records})
    run = Reference.run!(mission, revised, opts)
    assert run == Reference.run!(mission, revised, [standby_bounds: false] ++ opts)
    refute Map.has_key?(run["attitude_planning"], "standby_certificates")

    assert Enum.any?(run["attitude_planning"]["transitions"], fn plan ->
             Enum.any?(plan["phases"], &is_map(&1["source_phase"]))
           end)
  end

  test "a pessimistic reserve bound retries from the original charge" do
    {m, s, opts} = inputs()
    report = Reference.run!(m, s, opts)
    [a | _] = report["activities"]
    id = a["asset_id"]
    att = report["attitude_planning"]
    low = att["standby_certificates"][id]["energy"]["lower_energy_wh"]
    [model] = att["resource_feasibility"]["assets"][id]["models"]
    minimum = Enum.min(Enum.map(model["levels"], & &1["state_extrema"]["energy_wh"]["min"]))
    assert low < minimum

    tightened =
      put_in(
        s,
        ["resources", "assets", id, Access.at(0), "configuration", "reserve_wh"],
        (low + minimum) / 2
      )

    {fast, stages} =
      Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
        Reference.run!(m, tightened, opts)
      end)

    assert Map.get(stages, "solar_transfer_batches", 0) > 0
    assert fast["activities"] == report["activities"]

    refined = fast["attitude_planning"]["standby_certificates"][id]["energy"]
    assert Enum.any?(refined["phase_bounds"], &(&1["method"] == "sampled_phase_transfer"))
    assert refined["lower_energy_wh"] <= minimum

    marginal =
      put_in(
        tightened,
        ["resources", "assets", id, Access.at(0), "configuration", "reserve_wh"],
        minimum - 1.0e-8
      )

    fallback = Reference.run!(m, marginal, opts)
    assert fallback["activities"] == report["activities"]

    assert fallback["attitude_planning"]["standby_certificates"][id]["energy"]["method"] ==
             "sampled_full_timeline"
  end

  # VerifiedRouteTest forces stale snapshots with barriers in "an early retry
  # is checked against the ledger even when it fails". Here discovery may deliver
  # the next asset after its predecessor has already committed.
  test "bounded and forced recomputation publish the independently replayed winner" do
    {m, s, opts} = inputs()
    {m, s} = Orbital.MissionReference.ClusteredImagingFixture.transform(m, s)
    opts = Keyword.delete(opts, :interval_checks)
    sites = Map.new(m["requests"], &{&1["target"]["id"], %{"demand_s" => 40, "priority" => 1}})

    run = fn accel, force ->
      shared = %{mode: :bounded, sites: sites, site_change_s: 2, force_recompute: force}
      Reference.run_profiled!(m, s, [shared_demand: shared, standby_bounds: accel] ++ opts)
    end

    {fast, times} = run.(true, false)

    serial =
      opts
      |> Keyword.update!(:admission, &%{&1 | workers: 1})
      |> Keyword.put(:shared_demand, %{mode: :bounded, sites: sites, site_change_s: 2})
      |> Keyword.put(:standby_bounds, true)

    assert {^fast, serial_times} = Reference.run_profiled!(m, s, serial)
    assert serial_times["stale_retries"] == 0
    assert serial_times["peak_uncommitted_assets"] == 1
    assert serial_times["audit_count"] == times["audit_count"]
    assert Map.has_key?(times["committed_attempt_timings_ms"], "extension_screen")

    disabled = %{mode: :bounded, sites: sites, site_change_s: 2, route_screens: false}
    {plain, timings} = Reference.run_profiled!(m, s, [shared_demand: disabled] ++ opts)
    refute Map.has_key?(timings["committed_attempt_timings_ms"], "extension_screen")
    assert Enum.all?(plain["assets"], &(&1["screen_refusals"] == []))

    assert fast["activities"] != []
    assert times["committed_proposals"] == length(m["assets"])
    assert Enum.map(fast["assets"], & &1["asset_id"]) == Enum.map(m["assets"], & &1["id"])

    assert times["discarded_proposals"] ==
             times["stale_retries"] +
               Map.get(times["committed_attempt_timings_ms"], "stale_early_replans", 0)

    assert times["audit_count"] == length(Enum.uniq_by(fast["activities"], & &1["asset_id"]))
    assert times["audit_worker_ms"] > 0
    assert {^fast, forced} = run.(true, true)
    assert forced["audit_count"] == times["audit_count"]
    assert forced["committed_attempt_timings_ms"]["independent_route_replay"] > 0
    assert Enum.any?(fast["assets"], &is_map(&1["standby_certificate"]))
    {control, single_stage} = run.(false, false)
    assert single_stage["audit_count"] == 0

    assert update_in(fast, ["assets"], fn rows ->
             Enum.map(rows, &Map.delete(&1, "standby_certificate"))
           end) == control
  end

  test "limb enclosure declines gaps, grazing rays and non-exterior cells" do
    session = %{kind: "body_limb", scene: %{body: %{equatorial_radius_km: 1}}, low: 0, high: 180}
    cell = fn a, b, d -> {a, b, {0, 2, 0}, d} end
    ray = {1, 0, 0}

    assert Clearance.hold(
             [cell.(0, 1, 0.1), cell.(1, 2, 0.1)],
             0,
             2,
             ray,
             session
           )

    refute Clearance.hold(
             [cell.(0, 1, 0.1), cell.(1.1, 2, 0.1)],
             0,
             2,
             ray,
             session
           )

    refute Clearance.hold([{0, 2, :unknown, 0}], 0, 2, ray, session)
    refute Clearance.hold([cell.(0, 2, 1.1)], 0, 2, ray, session)

    refute Clearance.hold(
             [cell.(0, 2, 0)],
             0,
             2,
             {0.5, -:math.sqrt(0.75), 0},
             session
           )
  end

  test "a failed final check cannot publish a booking accepted by a bound" do
    ok = %{"assets" => %{"a" => %{"status" => "supported"}}}
    bad = put_in(ok, ["assets", "a", "status"], "violated")

    for {h, r} <- [{bad, ok}, {ok, bad}] do
      assert {:error, {:standby_audit_disagreement, "a"}} =
               Evaluator.audit([%{"asset_id" => "a"}], %{"a" => %{}}, h, r)
    end
  end
end
