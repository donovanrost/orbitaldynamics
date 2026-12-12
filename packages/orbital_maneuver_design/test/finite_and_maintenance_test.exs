defmodule Orbital.ManeuverDesign.FiniteAndMaintenanceTest do
  use ExUnit.Case, async: true
  alias Orbital.ManeuverDesign, as: MD
  alias MD.{Cases, Control, Designs, PlanSpec, Problem}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Foundation.Epoch
  alias Orbital.Foundation.Maneuver.FiniteBurn
  @full [{Gravity, [degree: 2]}, {AtmosphericDrag, []}]

  defp finite_problem do
    base = Cases.base(inclination: 0, forces: @full)
    f = FiniteBurn.new!("finite", Epoch.new!(300.0), 150, 12, 300, {1, 0, 0}, :vnc)

    %{
      base
      | scenario: %{base.scenario | maneuvers: [f]},
        controls: [
          %Control{
            burn_id: f.id,
            parameter: :duration,
            scale: 20,
            lower: 10,
            upper: 500,
            max_step: 40
          }
        ],
        goals: [%{at: 1800, quantity: :a, target: 6820.0, tolerance: 1.0e-9}]
    }
  end

  test "Orekit repropagation independently meets the corrected J2 and drag terminal goal" do
    p = finite_problem()
    assert {:ok, sol} = MD.solve(p)
    assert {:ok, _} = PlanSpec.validate(sol.plan)

    [duration, x, y, z, vx, vy, vz, a, mass] =
      File.read!(Path.join(__DIR__, "fixtures/finite_replay.csv"))
      |> String.trim()
      |> String.split("\n")
      |> List.last()
      |> String.split(",")
      |> Enum.map(&String.to_float/1)

    assert_in_delta hd(sol.burns).duration_s, duration, 1.0e-8
    assert_in_delta a, 6820, 1.0e-9
    assert_in_delta hd(sol.plan["burns"])["mass_after_kg"], mass, 1.0e-8
    scenario = %{p.scenario | maneuvers: sol.burns, duration_s: 1800, output_step_s: 1800}
    {:ok, arc} = Numerical.propagate(scenario, p.forces, p.integrator)
    final = List.last(arc.states)

    for {a, b} <- Enum.zip(Tuple.to_list(final.position_km), [x, y, z]),
        do: assert_in_delta(a, b, 1.0e-6)

    for {a, b} <- Enum.zip(Tuple.to_list(final.velocity_km_s), [vx, vy, vz]),
        do: assert_in_delta(a, b, 1.0e-9)
  end

  test "high-thrust finite transfer costs approach the two-impulse cost quadratically" do
    base = Cases.base()
    {:ok, p} = Designs.raising(base, 7000, averaged: false)
    {:ok, s} = MD.solve(p)

    costs =
      for thrust <- [100, 200, 400] do
        {:ok, p} =
          Designs.raising(base, 7000, averaged: false, finite: true, engine: Cases.engine(thrust))

        {:ok, finite} = MD.solve(p)
        finite.plan["total_delta_v_km_s"] - s.plan["total_delta_v_km_s"]
      end

    for [low, high] <- Enum.chunk_every(costs, 2, 1, :discard),
        do: assert_in_delta(low / high, 4, 0.04)
  end

  test "fixed-window drag makeup chains two solved burns and refines the quadrature" do
    base = Cases.base(forces: @full)

    {_, burns} =
      Enum.reduce([{"first", 100.0}, {"second", 6400.0}], {base, []}, fn {id, t}, {base, prior} ->
        window = {t + 10, 5550.0, 32}
        {:ok, p} = Designs.maintenance(base, t, window, 6780.0, id: id, engine: Cases.engine(100))
        {:ok, sol} = MD.solve(p)
        assert Enum.take(sol.burns, length(prior)) == prior
        [g] = p.goals

        check = %{
          p
          | scenario: %{p.scenario | maneuvers: sol.burns},
            goals: [%{g | window: {t + 10, 5550.0, 64}}]
        }

        {:ok, ctx, x} = Problem.prepare(check)
        {:ok, ev} = Problem.evaluate(ctx, x)
        assert abs(hd(ev.rows).residual) < 1.0e-4
        {%{base | scenario: %{base.scenario | maneuvers: sol.burns}}, sol.burns}
      end)

    assert length(burns) == 2
  end

  test "timing, pointing and thrust chain to the three raw direction selectors" do
    p = finite_problem()
    c = hd(p.controls)

    controls =
      for {name, scale, lo, hi} <- [
            {:point_u, 0.1, -1, 1},
            {:point_v, 0.1, -1, 1},
            {:start, 10, 0, 600},
            {:duration, 20, 10, 500},
            {:thrust, 1, 1, 50}
          ],
          do: %{c | parameter: name, scale: scale, lower: lo, upper: hi}

    p = %{
      p
      | controls: controls,
        goals: for(q <- [:x, :y, :z], do: %{at: 1800, quantity: q, target: 0, tolerance: 1})
    }

    {:ok, ctx, x} = Problem.prepare(p)
    x = List.replace_at(x, 0, 0.17)
    assert length(ctx.selectors) == 6
    {:ok, ev} = Problem.evaluate(ctx, x)

    for {c, j} <- Enum.with_index(controls) do
      h = c.scale * 1.0e-4
      {:ok, plus} = Problem.evaluate(ctx, List.update_at(x, j, &(&1 + h)))
      {:ok, minus} = Problem.evaluate(ctx, List.update_at(x, j, &(&1 - h)))

      for {row, a, b} <- Enum.zip([ev.rows, plus.rows, minus.rows]),
          do:
            assert_in_delta(
              Enum.at(row.jacobian, j) / c.scale,
              (a.value - b.value) / (2 * h),
              1.0e-5
            )
    end
  end

  test "failures distinguish constraints, budgets, rank, timing and fuel" do
    p = finite_problem()
    c = hd(p.controls)
    assert {:error, %{reason: :max_iterations, history: [_]}} = MD.solve(p, max_iterations: 0)
    assert {:error, %{reason: {:bound_stall, _}}} = MD.solve(%{p | controls: [%{c | upper: 150}]})

    assert {:error, %{reason: :goal_at_or_before_burn}} =
             MD.solve(%{p | goals: [%{hd(p.goals) | at: 450}]})

    assert {:error, %{reason: {:rank_deficient, _, _}}} =
             MD.solve(%{p | goals: [%{hd(p.goals) | quantity: :z, target: 1}]})

    sc = %{p.scenario.spacecraft | dry_mass_kg: 99.99, propellant_mass_kg: 0.01}

    assert {:error, %{reason: :propellant_exhausted}} =
             MD.solve(%{p | scenario: %{p.scenario | spacecraft: sc}})

    burns =
      for i <- 1..6,
          do: %{hd(p.scenario.maneuvers) | id: to_string(i), epoch: Epoch.new!(200 * i)}

    cs =
      for b <- burns,
          param <- [:point_u, :point_v],
          do: %{c | burn_id: b.id, parameter: param, lower: -1, upper: 1}

    assert {:error, %{reason: :selector_limit}} =
             MD.solve(%{p | controls: cs, scenario: %{p.scenario | maneuvers: burns}})
  end
end
