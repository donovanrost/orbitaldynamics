defmodule Orbital.ManeuverDesign.StationKeepingTest do
  use ExUnit.Case, async: true
  alias Orbital.ManeuverDesign.{Budget, StationCases, StationKeeping, StationKeepingSpec}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.Vector3

  alias Orbital.ManeuverDesign.StationVerification

  test "circular drag makeup at 400 and 500 km matches integrated drag and rotating atmosphere" do
    for r <- [6778.1363, 6878.1363] do
      drag = StationVerification.drag("leo", r, 125, 14)
      assert drag.burns > 0
      assert_in_delta drag.integral_ratio, 1, 0.02
      assert_in_delta drag.analytic_ratio, 1, 0.05
    end
  end

  test "GEO skips safe longitude opportunities only while the mean eccentricity target is satisfied" do
    {b, s, {m, opts}} =
      StationCases.build("geo", 21, 75, geo: %{eccentricity_target: 0.0, north_south: false})

    b = %{b | forces: [{Numerical.Gravity, []}]}
    {:ok, coast} = StationKeeping.run(b, s, "bol", {m, opts})
    assert coast.burns == []
    skipped = Enum.filter(coast.plan["cycles"], &(&1["opportunity"] == "east_west"))
    assert length(skipped) == 3

    for row <- skipped do
      assert row["decision"] == "coast"

      assert row["predicted_geographic_peak_rad"] + row["turning_point_reserve_rad"] <
               opts.half_width_rad

      assert row["realised_peak_rad"] < opts.half_width_rad
    end

    {:ok, correction} =
      StationKeeping.run(b, s, "bol", {m, %{opts | eccentricity_target: 0.0001}})

    assert length(correction.burns) >= 2
  end

  @tag :integration
  test "isolated GEO drift, eccentricity and inclination control recover independent costs" do
    for slot <- [35, 75, 165] do
      {actual, analytic} = StationVerification.drift(slot)
      assert_in_delta actual, analytic, max(0.1, 0.1 * analytic)
    end

    {actual, analytic, _context} = StationVerification.eccentricity()
    assert_in_delta actual / analytic, 1, 0.05
    {actual, analytic} = StationVerification.inclination()
    assert_in_delta actual / analytic, 1, 0.03
  end

  @tag :integration
  test "seven and fourteen day longitude cycles predict their geographic peaks at 35 degrees east" do
    for {days, limit_deg} <- [{7, 0.025}, {14, 0.05}] do
      {b, s, p} = StationCases.build("geo", 180, 35, geo: %{cycle_s: days * 86400})
      {:ok, result} = StationKeeping.run(b, s, "bol", p)
      assert result.plan["termination"] == "horizon_reached"
      cycles = Enum.filter(result.plan["cycles"], &(&1["axis"] == "east_west"))
      assert length(cycles) >= div(180, days)

      for row <- cycles do
        refute row["cycle_infeasible"]
        assert row["realised_peak_rad"] < limit_deg * :math.pi() / 180

        assert_in_delta row["predicted_geographic_peak_rad"],
                        row["realised_peak_rad"],
                        0.005 * :math.pi() / 180
      end
    end
  end

  @tag :integration
  test "GEO resumes with independently rebuilt force configuration" do
    {b, s, p} = StationCases.build("geo", 30, 35)
    {:ok, full} = StationKeeping.run(b, s, "bol", p)
    {:paused, cp, _} = StationKeeping.run(b, s, "bol", p, cycles: 2)
    {fresh, sys, policy} = StationCases.build("geo", 30, 35)
    {:ok, resumed} = StationKeeping.run(fresh, sys, "bol", policy, checkpoint: cp)
    assert JSON.encode!(full.plan) == JSON.encode!(resumed.plan)
  end

  test "committed pairs resume identically and budget charges the planned mass" do
    {b, s, p} = StationCases.build("leo", 10, 0)
    {:ok, r} = StationKeeping.run(b, s, "bol", p)
    assert [_ | _] = r.burns
    assert {:ok, _} = StationKeepingSpec.validate(r.plan)
    assert {:paused, cp, _} = StationKeeping.run(b, s, "bol", p, cycles: 1)
    {fresh, sys, policy} = StationCases.build("leo", 10, 0)
    assert {:ok, resumed} = StationKeeping.run(fresh, sys, "bol", policy, checkpoint: cp)

    assert {:error, :checkpoint_mismatch} =
             StationKeeping.run(b, s, "bol", p, checkpoint: %{cp | mass: cp.mass + 1})

    assert JSON.encode!(r.plan) == JSON.encode!(resumed.plan)

    assert {:error, :checkpoint_mismatch} =
             StationKeeping.run(b, s, "bol", p, checkpoint: cp, subdivisions: 64)

    entry = %{"plan" => r.plan, "mode" => "bol", "phase" => "operation", "category" => "drag"}
    assert {:ok, report} = Budget.evaluate(s, [entry])
    assert_in_delta report["propellant_used_kg"], r.plan["propellant_used_kg"], 1.0e-12
    assert {:ok, stopped} = StationKeeping.run(b, s, "bol", p, max_burns: 1)
    assert stopped.plan["termination"] == "max_burns"
    assert stopped.burns == []
    assert {:ok, empty} = Budget.evaluate(s, [%{entry | "plan" => stopped.plan}])
    assert empty["propellant_used_kg"] == 0
  end

  test "rebased mass protects the pool when the second impulse is unaffordable" do
    {b, s, p} = StationCases.build("leo", 10, 0)
    {:ok, r} = StationKeeping.run(b, s, "bol", p)
    [first, second | _] = r.plan["burns"]
    usable = first["propellant_used_kg"] + 0.25 * second["propellant_used_kg"]
    s = %{s | floor_kg: s.floor_kg + s.usable_kg - usable, usable_kg: usable}
    {:ok, r} = StationKeeping.run(b, s, "bol", p)
    assert r.plan["termination"] == "propellant_floor"
    assert r.plan["burns"] == []
  end

  test "deadband, settling, pair spacing and a horizon inside the next cycle" do
    {b, s, {m, opts}} = StationCases.build("leo", 2, 0)
    p = {m, %{opts | band_km: {6778.3, 6778.9}}}
    {:ok, dead} = StationKeeping.run(b, s, "bol", p, min_delta_v_km_s: 0.1)
    assert dead.burns == []
    assert dead.metrics.skipped_solves > 0
    assert dead.metrics.evaluations == 0

    {:ok, short} =
      StationKeeping.run(%{b | scenario: %{b.scenario | duration_s: 10 * 86400}}, s, "bol", p,
        settling_s: 20 * 86400
      )

    assert short.plan["termination"] == "horizon_reached_pending_burn"
    assert length(short.burns) == 2
    {:ok, spacing} = StationKeeping.run(b, s, "bol", p, min_spacing_s: 4000)
    assert spacing.plan["termination"] == "infeasible_burn_spacing"
    assert spacing.burns == []
  end

  @tag timeout: 120_000
  test "six-month combined GEO schedules stay inside their geographic boxes on a finer replay" do
    for slot <- [35, 75, 165] do
      {b, s, p} = StationCases.build("geo", 180, slot)
      {:ok, r} = StationKeeping.run(b, s, "bol", p, min_spacing_s: 600)
      assert r.plan["termination"] in ["horizon_reached", "horizon_reached_pending_burn"]
      assert r.plan["delta_v_km_s_by_axis"]["east_west"] > 0
      assert r.plan["delta_v_km_s_by_axis"]["north_south"] > 0

      for segment <- r.plan["segments"],
          {_, v} <- segment["observations"],
          do: assert(v["excursions"] == [])

      times = Enum.to_list(0..trunc(b.scenario.duration_s)//600)

      {:ok, replay} =
        Numerical.propagate_at(%{b.scenario | maneuvers: r.burns}, b.forces, b.integrator, times)

      for {state, t} <- Enum.zip(replay.states, times) do
        {x, y, z} = state.position_km
        l = :math.atan2(y, x) - 7.292115e-5 * t
        assert abs(:math.atan2(:math.sin(l), :math.cos(l))) < :math.pi() / 3600
        assert abs(:math.atan2(z, :math.sqrt(x * x + y * y))) < :math.pi() / 3600
      end
    end
  end

  @tag timeout: 120_000
  test "Cartesian repropagation matches independent Orekit positions at each scheduled impulse" do
    for {kind, days, slot} <- [{"leo", 30, 0}, {"geo", 90, 35}] do
      {b, s, p} = StationCases.build(kind, days, slot)
      {:ok, r} = StationKeeping.run(b, s, "bol", p)
      assert r.plan["termination"] in ["horizon_reached", "horizon_reached_pending_burn"]

      lines =
        File.read!(Path.join(__DIR__, "fixtures/station_#{kind}_replay.csv"))
        |> String.split("\n", trim: true)

      [label, left, right] = String.split(List.last(lines), ",")

      case label do
        "max_abs_lon_lat_deg" ->
          assert max(String.to_float(left), String.to_float(right)) < 0.05

        "min_max_mean_a_km" ->
          assert String.to_float(left) >= 6777.8363
          assert String.to_float(right) <= 6778.4363
      end

      rows =
        for line <- Enum.drop(lines, -1),
            do: Enum.map(String.split(line, ","), &elem(Float.parse(&1), 0))

      origin = Orbital.Foundation.Epoch.to_seconds(b.scenario.initial_state.epoch)
      assert length(rows) == length(r.burns) + 1
      times = Enum.map(rows, fn [t | _] -> t - origin end)

      # Drag makeup re-solves the crossing on each coast. Bound the change in
      # epoch error by two root brackets per cycle, and accumulated drift by
      # one microradian of orbital phase (about 0.88 ms or 6.78 m at 400 km).
      n = :math.sqrt(b.mu / :math.pow(Vector3.norm(b.scenario.initial_state.position_km), 3))
      two_brackets = 2 * StationKeeping.Arc.root_tolerance_s()

      Enum.zip(r.burns, rows)
      |> Enum.reduce(0.0, fn {burn, [t | _]}, previous ->
        error = Orbital.Foundation.Epoch.to_seconds(burn.epoch) - t
        {_, _, normal} = burn.delta_v_km_s

        cond do
          kind == "leo" ->
            assert_in_delta error, previous, two_brackets
            assert abs(error) * n <= 1.0e-6

          normal != 0 ->
            assert abs(error) * 7.292115e-5 <= 1.0e-6

          true ->
            assert abs(error) <= two_brackets
        end

        error
      end)

      {:ok, replay} =
        Numerical.propagate_at(%{b.scenario | maneuvers: r.burns}, b.forces, b.integrator, times)

      errors =
        Enum.zip_with(rows, replay.states, fn [_, x, y, z], s ->
          Vector3.norm(Vector3.subtract({x, y, z}, s.position_km))
        end)

      # Compare at the original Orekit timestamps to within one metre.
      assert Enum.max(errors) < 0.001
    end
  end

  test "controls independently timed ascending nodes on a supplied repeat orbit" do
    alias Orbital.ManeuverDesign.{StationKeeping, StationCases}
    alias StationKeeping.GroundTrack
    alias Orbital.Astro.Propagators.Numerical
    omega = 7.292115e-5
    period = 2 * :math.pi() / omega / 15
    r = :math.pow(398_600.4418 * :math.pow(period / (2 * :math.pi()), 2), 1 / 3)
    {b, s, _} = StationCases.build("leo", 30, 0, radius: r)
    st = b.scenario.initial_state
    v = :math.sqrt(b.mu / r)
    sc = %{b.scenario.spacecraft | area_m2: 1.5}

    b = %{
      b
      | forces: [{Numerical.Gravity, []}, List.last(b.forces)],
        scenario: %{
          b.scenario
          | spacecraft: sc,
            initial_state: %{st | velocity_km_s: {0, v * :math.cos(0.8), v * :math.sin(0.8)}}
        }
    }

    frame = {:uniform_rotation, st.epoch, 0, omega}
    width = 0.001

    policy =
      {GroundTrack,
       %{
         reference_epoch: st.epoch,
         reference_longitude_rad: 0,
         nodal_period_s: period,
         revolutions: 15,
         days: 1,
         half_width_rad: width,
         body_frame: frame
       }}

    {:ok, sol} = StationKeeping.run(b, s, "bol", policy, lead_s: 2 * period)
    assert length(sol.burns) >= 4
    assert sol.plan["termination"] == "horizon_reached"
    dt = 100

    {:ok, arc} =
      Numerical.propagate_at(
        %{b.scenario | maneuvers: sol.burns},
        b.forces,
        b.integrator,
        Enum.to_list(0..trunc(b.scenario.duration_s)//dt)
      )

    errors =
      for [a, b] <- Enum.chunk_every(arc.states, 2, 1, :discard),
          elem(a.position_km, 2) <= 0 and elem(b.position_km, 2) > 0 do
        z = elem(a.position_km, 2)

        t =
          Orbital.Foundation.Epoch.to_seconds(a.epoch) -
            Orbital.Foundation.Epoch.to_seconds(st.epoch) +
            dt * z / (z - elem(b.position_km, 2))

        abs(StationKeeping.Arc.wrap(omega * t - 2 * :math.pi() * round(t / period) / 15))
      end

    assert length(errors) > 400
    assert Enum.max(errors) < width
  end
end
