defmodule Orbital.ManeuverDesign.TargetingTest do
  use ExUnit.Case, async: true
  alias Orbital.ManeuverDesign, as: MD
  alias MD.{Cases, Designs, Goal, Linear, Plan, Problem}
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  @full [{Gravity, [degree: 2]}, {AtmosphericDrag, []}]

  test "pivoted rectangular least squares and scaled minimum norm" do
    {:ok, [a, b], 2, ratio} = Linear.step([[0, 10], [1, 0], [1, 0]], [10, 1, 3])
    assert_in_delta ratio, :math.sqrt(2) / 10, 1.0e-14
    assert_in_delta a, 2, 1.0e-14
    assert_in_delta b, 1, 1.0e-14
    {:ok, [x, y, z], 2, _ratio} = Linear.step([[1, 1, 0], [0, 0, 3]], [2, 6])
    for {v, w} <- Enum.zip([x, y, z], [1, 1, 2]), do: assert_in_delta(v, w, 1.0e-14)
    assert {:error, 1, _} = Linear.step([[1, 1], [2, 2]], [1, 2])
  end

  test "two-body transfers, phasing and plane changes recover independent circular costs" do
    base = Cases.base()
    r = 6778.1363
    mu = base.mu
    v = :math.sqrt(mu / r)
    p0 = 2 * :math.pi() * r / v

    for {result, dv} <- [
          {Designs.raising(base, 7100, averaged: false), transfer(mu, r, 7100)},
          {Designs.raising(base, 7100, intermediate_radius: 8100, averaged: false),
           bielliptic(mu, r, 8100, 7100)},
          {Designs.plane_change(base, 0.52, 0), 2 * v * :math.sin(0.07 / 2)},
          {Designs.plane_change(base, 0.52, 0.1),
           v *
             :math.sqrt(
               2 -
                 2 *
                   (:math.cos(0.45) * :math.cos(0.52) +
                      :math.sin(0.45) * :math.sin(0.52) * :math.cos(0.1))
             )},
          {Designs.phase_return(base, 0.05, 2.5 * p0), phase_cost(mu, r, 0.05, 2)},
          {Designs.phase_at(base, 0.05 + :math.pi(), 2.5 * p0), phase_cost(mu, r, 0.05, 2)}
        ] do
      assert {:ok, p} = result
      assert {:ok, sol} = MD.solve(p)
      assert_in_delta sol.plan["total_delta_v_km_s"], dv, 1.0e-9
      assert Enum.all?(sol.plan["goals"], &(abs(&1["residual"]) <= &1["tolerance"]))
    end

    assert {:error, :no_feasible_phasing_orbit} = Designs.phase_return(base, 2.5, p0)

    assert {:error, :insufficient_lead_in} =
             Designs.raising(base, 7100, finite: true, engine: Cases.engine(50), departure: 0)
  end

  test "return phasing crosses the departure longitude at the solved restoration epoch" do
    base = Cases.base(inclination: 0)
    {:ok, p} = Designs.phase_return(base, 0.12, 14000)
    {:ok, s} = MD.solve(p)
    [departure, restore] = s.burns
    r = Vector3.norm(base.scenario.initial_state.position_km)
    v = :math.sqrt(p.mu / r) + elem(departure.delta_v_km_s, 1)
    a = 1 / (2 / r - v * v / p.mu)
    coast = Epoch.to_seconds(restore.epoch) - Epoch.to_seconds(departure.epoch)
    revolutions = coast * :math.sqrt(p.mu / (a * a * a)) / (2 * :math.pi())
    assert_in_delta revolutions, round(revolutions), 1.0e-12

    assert_in_delta 2 * :math.pi() * revolutions - coast * :math.sqrt(p.mu / (r * r * r)),
                    0.12,
                    1.0e-11

    {:ok, arc} =
      Orbital.Astro.Propagators.Numerical.propagate(
        %{p.scenario | maneuvers: s.burns, duration_s: coast, output_step_s: coast},
        p.forces,
        p.integrator
      )

    assert Vector3.norm(
             Vector3.subtract(
               List.last(arc.states).position_km,
               base.scenario.initial_state.position_km
             )
           ) < 1.0e-6
  end

  test "both phasing goals correct their circular seeds in zonal gravity" do
    base = Cases.base(forces: [{Gravity, [degree: 2]}])
    deadline = 14_000
    longitude = deadline * :math.sqrt(base.mu / :math.pow(6778.1363, 3)) + 0.08

    for {:ok, p} <- [
          Designs.phase_return(base, 0.08, deadline),
          Designs.phase_at(base, longitude, deadline)
        ] do
      assert {:ok, s} = MD.solve(p)
      assert length(s.history) in 2..9
    end
  end

  test "trial schedules reject crossing a fixed impulse before evaluating a new arc" do
    {:ok, p} = Designs.raising(Cases.base(), 7000, averaged: false)
    {:ok, ctx, x} = Problem.prepare(p)
    assert {:error, :burn_order} = Problem.evaluate(ctx, List.replace_at(x, -1, 1.0))
  end

  defp transfer(mu, r, s),
    do:
      abs(:math.sqrt(mu / r) * (:math.sqrt(2 * s / (r + s)) - 1)) +
        abs(:math.sqrt(mu / s) * (1 - :math.sqrt(2 * r / (r + s))))

  defp bielliptic(mu, r, b, s),
    do:
      transfer(mu, r, b) + transfer(mu, b, s) -
        2 *
          min(
            :math.sqrt(mu / b) * (1 - :math.sqrt(2 * r / (r + b))),
            :math.sqrt(mu / b) * (1 - :math.sqrt(2 * s / (s + b)))
          )

  defp phase_cost(mu, r, shift, k) do
    a = r * :math.pow(1 - shift / (2 * :math.pi() * k), 2 / 3)
    2 * abs(:math.sqrt(mu * (2 / r - 1 / a)) - :math.sqrt(mu / r))
  end

  test "every Cartesian and element gradient chained to a maneuver matches repropagation" do
    {:ok, p} = Designs.raising(Cases.base(), 7100, averaged: false)

    quantities = [
      :x,
      :y,
      :z,
      :vx,
      :vy,
      :vz,
      :radius,
      :a,
      :hx,
      :hy,
      :ex,
      :ey,
      :longitude,
      :u,
      :inclination,
      :raan
    ]

    goals =
      Enum.map(quantities, &%{quantity: &1, at: 3500.0, target: 0.0, tolerance: 1.0}) ++
        Enum.map(
          [:a, :hx, :hy, :ex, :ey],
          &%{quantity: &1, window: {3600, 5000, 8}, target: 0.0, tolerance: 1.0}
        )

    {:ok, ctx, x} = Problem.prepare(%{p | goals: goals})
    {:ok, nom} = Problem.evaluate(ctx, x)

    for {c, j} <- Enum.with_index(p.controls) do
      h = if c.parameter == :epoch, do: 0.02, else: 1.0e-6
      {:ok, plus} = Problem.evaluate(ctx, List.update_at(x, j, &(&1 + h)))
      {:ok, minus} = Problem.evaluate(ctx, List.update_at(x, j, &(&1 - h)))

      for {row, a, b} <- Enum.zip([nom.rows, plus.rows, minus.rows]) do
        fd = (a.value - b.value) / (2 * h)
        assert_in_delta Enum.at(row.gradient, j), fd, 3.0e-5 * max(1, abs(fd))
      end
    end

    s = Cases.base(inclination: 0).scenario.initial_state
    assert {:ok, _, _} = Goal.value_gradient(s, :longitude, p.mu)

    for q <- [:u, :raan, :inclination],
        do: assert({:error, {:singular_goal, ^q}} = Goal.value_gradient(s, q, p.mu))
  end

  test "J2 and drag recover from a grid of perturbed transfers and plans replay" do
    {:ok, p} = Designs.raising(Cases.base(forces: @full), 7000, engine: Cases.engine(100))

    for bias <- [-0.008, 0.0, 0.008], timing <- [-30, 30] do
      [b, c] = p.scenario.maneuvers
      b = %{b | delta_v_km_s: Vector3.add(b.delta_v_km_s, {0, bias, 0})}
      c = %{c | epoch: Epoch.add(c.epoch, timing)}
      assert {:ok, sol} = MD.solve(%{p | scenario: %{p.scenario | maneuvers: [b, c]}})
      assert length(sol.history) in 2..9
      {:ok, burns} = Plan.replay(sol.plan, p.scenario.initial_state.frame)
      assert burns == sol.burns
      {:ok, ctx, x} = Problem.prepare(%{p | scenario: %{p.scenario | maneuvers: burns}})
      {:ok, ev} = Problem.evaluate(ctx, x)

      assert Enum.all?(Enum.zip(ev.rows, p.goals), fn {row, goal} ->
               abs(row.residual) <= goal.tolerance
             end)

      meta = %{"TIME_SYSTEM" => "TDB", "REF_FRAME" => "EME2000"}
      assert {:ok, blocks} = Plan.opm_blocks(sol, meta)

      for {block, burn} <- Enum.zip(blocks, burns) do
        assert {:ok, b} = Orbital.Ccsds.Opm.to_burn(block, meta, burn.id, isp_s: 300)
        assert b.delta_v_km_s == burn.delta_v_km_s
      end
    end
  end
end
