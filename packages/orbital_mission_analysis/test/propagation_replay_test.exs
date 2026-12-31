Code.require_file("../../../examples/propagation_replay_consumer/ground.exs", __DIR__)

defmodule Orbital.MissionAnalysis.PropagationReplayTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.EventDetectors.AccessWindows
  alias Orbital.Foundation.SurfaceSite
  alias Orbital.MissionAnalysis.ReportData

  alias Orbital.Astro.{
    FrameTransform,
    SphericalScene,
    Propagators.Numerical,
    Environment.Ephemeris
  }

  alias Orbital.Foundation.{Epoch, Frame, CentralBody, Vector3}

  alias Orbital.MissionAnalysis.{
    TimelineCase,
    BatteryReplayCase,
    SolarCases,
    Resource.Battery,
    Resource.Runner
  }

  defmodule SceneInput do
    @moduledoc false
    def describe({sun, _}),
      do: %{
        "source" => sun.identity,
        "coverage" => %{"starts_at_s" => sun.lo, "ends_at_s" => sun.hi}
      }

    def sun_range_bounds(_), do: {140_000_000.0, 155_000_000.0}

    def at(epoch, {sun, tl}) do
      frame = Frame.earth_inertial_j2000()
      {:ok, tr} = FrameTransform.prepare(frame, Frame.itrf(), epoch, tl)
      r = Ephemeris.at(sun, epoch)

      {:ok,
       %{
         epoch: epoch,
         frame: frame,
         sun_position_km: r,
         sun_direction: Vector3.scale(r, 1 / Vector3.norm(r)),
         to_fixed: tr.matrix
       }}
    end
  end

  # SolarArray consumes absolute TDB. Battery and recorder share elapsed TAI.
  defmodule ClockedSolar do
    @moduledoc false
    @behaviour Orbital.MissionAnalysis.Resource.Generation
    alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
    def id, do: "test.clocked_solar"

    def prepare(asset, scene, c) do
      {:ok, s, ass} = SolarArray.prepare(asset, scene, c)
      {sun, _} = scene.environment_config
      zero = Epoch.convert!(Epoch.new!(sun.lo, :tdb), :tai)
      stop = Epoch.diff(Epoch.convert!(Epoch.new!(sun.hi, :tdb), :tai), zero)
      {:ok, {s, zero, stop}, ass}
    end

    def boundaries({s, zero, _stop}),
      do:
        for(
          t <- SolarArray.boundaries(s),
          do: Epoch.diff(Epoch.convert!(Epoch.new!(t, :tdb), :tai), zero)
        )

    def evaluate(i, {s, zero, stop}) do
      {sun, _} = s.scene.environment_config

      at = fn
        t when t == 0 -> sun.lo
        ^stop -> sun.hi
        t -> Epoch.to_seconds(Epoch.convert!(Epoch.add(zero, t), :tdb))
      end

      SolarArray.evaluate(
        %{
          i
          | epoch_s: Epoch.to_seconds(i.spacecraft_state.epoch),
            interval_start_s: at.(i.interval_start_s),
            interval_end_s: at.(i.interval_end_s)
        },
        s
      )
    end
  end

  def run_arc(t) do
    {sc, full, sun} = PropagationReplay.inputs(t)
    a = sc.initial_state.epoch
    {_, tl} = PropagationReplay.timeline(t)
    {:ok, tr} = Numerical.propagate(sc, full, PropagationReplay.integrator())

    {:ok, [pass]} =
      AccessWindows.detect(tr,
        ground_station: SurfaceSite.new!(:greenwich, 0, 0),
        earth_orientation: tl,
        boundary_refinement: :linear_sample_crossing
      )

    %{start_sample_index: first, end_sample_index: last} = pass.metadata

    scene =
      SphericalScene.new!(
        CentralBody.new!(:earth, 398_600.4418, equatorial_radius_km: 6378.1363),
        Frame.earth_inertial_j2000(),
        :tdb,
        {SceneInput, {sun, tl}}
      )

    solar =
      SolarCases.finite_config()
      |> Map.delete("solar_distance_km")
      |> Map.put("solar_radius_km", 695_700)
      |> put_in(["panels", Access.at(0), "normal_body"], [0, -1, 0])
      |> put_in(["panels", Access.at(0), "area_m2"], 0.3)

    c = BatteryReplayCase.config(:energy) |> Map.put("generation", solar)
    {:ok, s, ass} = Battery.prepare_with_generation(nil, scene, c, {ClockedSolar, solar})

    power = %{
      id: "power",
      module: Battery,
      session: s,
      initial: Battery.initial(s),
      assumptions: ass,
      boundary_status: :complete
    }

    edges = PropagationReplay.edges(a)
    stop = List.last(edges)

    seg =
      TimelineCase.segment(0.0, stop, 3, 2, 0)
      |> put_in([:mode, "parameters", "power_load_w"], 50)

    config =
      TimelineCase.config(100_000, 8, 6, 4)
      |> Map.put("downlink_contacts", [
        TimelineCase.contact(Enum.at(edges, 6 * first), Enum.at(edges, 6 * (last + 1)), "pass")
      ])

    [asset, segments, _, [memory], policy, _, cache, false] =
      TimelineCase.inputs([seg], false, stop, config)

    sample = fn _, dt ->
      epoch =
        cond do
          dt == 0 -> a
          dt == stop -> Epoch.add(a, 6000)
          true -> PropagationReplay.at(a, dt)
        end

      Numerical.DenseEphemeris.at(tr.assumptions.dense_ephemeris, epoch)
    end

    {:ok, report, ctx} =
      Runner.sampled(
        asset,
        segments,
        edges,
        [power, memory],
        policy,
        sample,
        Map.put(cache, :resource_state_at, sample),
        false
      )

    {ReportData.encode(report), ctx.resource.evaluations}
  end

  test "elapsed battery and recorder histories follow the same dated orbit" do
    for t <- [0, 820_497_600] do
      {report, 1202} = run_arc(t)
      [power, memory] = for m <- report["models"], do: hd(m["levels"])
      assert power["status"] == "violated"
      assert memory["status"] == "supported"
      assert length(power["samples"]) == 601
      assert length(memory["samples"]) == 601
      rows = PropagationReplay.rows("resources", t)
      assert length(rows) == 600

      for {[time, fraction, watts, energy, bits], p, m} <-
            Enum.zip([rows, tl(power["samples"]), tl(memory["samples"])]) do
        assert_in_delta p["ends_at_s"], time, 1.0e-10
        assert m["ends_at_s"] == p["ends_at_s"]
        visible = p["metrics"]["generation_evidence"]["visible_fraction"]

        if fraction in [0.0, 1.0],
          do: assert(visible == fraction),
          else: assert(visible > 0 and visible < 1)

        assert_in_delta visible, fraction, 1.0e-7

        for {x, y} <- [
              {p["state"]["energy_wh"], energy},
              {p["metrics"]["generation_w"], watts},
              {m["state"]["stored_bit"], bits}
            ] do
          assert_in_delta x, y, 1.0e-9 * (1 + abs(y))
        end
      end

      [i, at, margin] = Enum.take(hd(PropagationReplay.rows("events", t)), -3)
      issue = power["first_issue"]
      assert hd(issue["checks"])["id"] == "battery_reserve"
      assert issue["starts_at_s"] == Enum.at(power["samples"], trunc(i) + 1)["starts_at_s"]

      assert_in_delta issue["starts_at_s"] + issue["metrics"]["reserve_crossing_offset_s"],
                      at,
                      1.0e-6

      assert_in_delta hd(issue["checks"])["margin"], margin, 1.0e-9
    end
  end
end
