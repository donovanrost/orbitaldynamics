defmodule Orbital.ManeuverDesign.StationKeepingTest do
  use ExUnit.Case, async: true
  alias Orbital.ManeuverDesign.{Budget, StationCases, StationKeeping, StationKeepingSpec}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.Vector3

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
    for {kind, days, slot, tol} <- [{"leo", 30, 0, 0.05}, {"geo", 90, 35, 1.0}] do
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

      origin = b.scenario.initial_state.epoch.seconds_since_j2000
      assert length(rows) == length(r.burns) + 1
      times = Enum.map(rows, fn [t | _] -> t - origin end)

      for {burn, [t | _]} <- Enum.zip(r.burns, rows),
          do: assert_in_delta(burn.epoch.seconds_since_j2000, t, 2.0e-4)

      {:ok, replay} =
        Numerical.propagate_at(%{b.scenario | maneuvers: r.burns}, b.forces, b.integrator, times)

      errors =
        Enum.zip_with(rows, replay.states, fn [_, x, y, z], s ->
          Vector3.norm(Vector3.subtract({x, y, z}, s.position_km))
        end)

      assert Enum.max(errors) < tol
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
          a.epoch.seconds_since_j2000 - st.epoch.seconds_since_j2000 +
            dt * z / (z - elem(b.position_km, 2))

        abs(StationKeeping.Arc.wrap(omega * t - 2 * :math.pi() * round(t / period) / 15))
      end

    assert length(errors) > 400
    assert Enum.max(errors) < width
  end
end
