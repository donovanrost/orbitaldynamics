defmodule Orbital.ManeuverDesign.ReferenceOrbitTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.Numerical
  alias Numerical.Gravity
  alias Orbital.ManeuverDesign, as: MD
  alias MD.{Cases, Designs, Goal}

  defp mid_arc do
    p = Cases.base(forces: [{Gravity, [degree: 2]}, {AtmosphericDrag, []}])
    [state] = states(p, p.scenario, [777])
    %{p | scenario: %{p.scenario | initial_state: state, duration_s: 100_000}}
  end

  defp states(p, scenario, times) do
    {:ok, arc} = Numerical.propagate_at(scenario, p.forces, p.integrator, times)
    arc.states
  end

  defp value(p, state, q) do
    {:ok, v, _} = Goal.value_gradient(state, q, p.mu)
    v
  end

  defp window(p, sc, t, period, n) do
    states(p, sc, for(i <- 0..n, do: t + period * i / n))
  end

  defp mean(p, states, q) do
    vs = Enum.map(states, &value(p, &1, q))
    (Enum.sum(vs) - (hd(vs) + List.last(vs)) / 2) / (length(vs) - 1)
  end

  test "perturbed initial state restores the reference shape and holds the phase over ten revolutions" do
    base = mid_arc()
    shift = 0.08
    at = 14000
    [s] = states(base, base.scenario, [at])
    l = value(base, s, :longitude)
    assert {:ok, raise_problem} = Designs.raising(base, 7000)
    assert {:ok, _} = MD.solve(raise_problem)

    for result <- [Designs.phase_return(base, shift, at), Designs.phase_at(base, l + shift, at)] do
      assert {:ok, p} = result
      assert {:ok, sol} = MD.solve(p)
      phase = Enum.find(p.goals, &(&1.quantity == :longitude))
      {_, period, _} = hd(p.goals).window
      times = [phase.at, phase.at + 10 * period]
      expected = states(p, base.scenario, times)
      actual = states(p, %{p.scenario | maneuvers: sol.burns}, times)

      [initial, later] =
        Enum.zip_with(actual, expected, fn a, b ->
          Goal.residual(value(p, a, :longitude), value(p, b, :longitude) + shift, true)
        end)

      assert abs(initial) < 1.0e-9
      assert abs(later) < 4.0e-5
    end
  end

  test "return phasing retains a previously solved drag-makeup impulse on its reference" do
    base = mid_arc()
    {:ok, makeup} = Designs.maintenance(base, 10, {30, 5550}, 6780, id: "prior makeup")
    {:ok, prior} = MD.solve(makeup)
    base = %{base | scenario: %{base.scenario | maneuvers: prior.burns}}
    {:ok, p} = Designs.phase_return(base, 0.08, 14000, departure: 150)
    {:ok, solution} = MD.solve(p)
    assert hd(solution.burns) == hd(prior.burns)
    phase = Enum.find(p.goals, &(&1.quantity == :longitude))
    {_, period, _} = hd(p.goals).window
    times = [phase.at, phase.at + 10 * period]
    reference = states(p, base.scenario, times)
    solved = states(p, %{p.scenario | maneuvers: solution.burns}, times)

    [initial, later] =
      Enum.zip_with(solved, reference, fn a, b ->
        Goal.residual(value(p, a, :longitude), value(p, b, :longitude) + 0.08, true)
      end)

    assert abs(initial) < 1.0e-9
    assert abs(later) < 4.0e-5
  end

  test "mean inclination and ascending node at insertion and after nodal precession" do
    base = mid_arc()
    {:ok, p} = Designs.plane_change(base, 0.48, 0.1)
    {:ok, sol} = MD.solve(p)
    sc = %{p.scenario | maneuvers: sol.burns}
    {t, period, _} = hd(p.goals).window

    for n <- [0, 10] do
      states = window(p, sc, t + n * period, period, 32)
      hx = mean(p, states, :hx)
      hy = mean(p, states, :hy)
      i = 2 * :math.atan(:math.sqrt(hx * hx + hy * hy))
      omega = :math.atan2(hy, hx)
      assert_in_delta i, 0.48, 2.0e-5
      # First-order secular nodal drift of a nearly circular orbit.
      body = sc.central_body
      radius = List.last(p.goals).target

      drift =
        -1.5 * body.j2 * :math.sqrt(p.mu / :math.pow(radius, 3)) *
          :math.pow(body.equatorial_radius_km / radius, 2) * :math.cos(0.48)

      assert_in_delta omega, 0.1 + n * period * drift, 5.0e-4
    end
  end

  test "a fixed-period mean has a measurable window bias distinct from quadrature error" do
    base = Cases.base(forces: [{Gravity, [degree: 2]}])
    {:ok, p} = Designs.raising(base, 7000)
    {:ok, sol} = MD.solve(p)
    sc = %{p.scenario | maneuvers: sol.burns, duration_s: 100_000}
    {t, period, _} = hd(p.goals).window
    ten = window(p, sc, t, 10 * period, 320)
    one = mean(p, Enum.take(ten, 33), :a)
    assert_in_delta one, 7000, 1.0e-6
    assert_in_delta one - mean(p, ten, :a), 0.00048, 0.00002

    u = value(p, hd(ten), :u)

    residual = fn dt ->
      [s] = states(p, sc, [t + dt])
      Goal.residual(value(p, s, :u), u, true)
    end

    {_, draconic} =
      Enum.reduce(1..3, {period - 20, period + 20}, fn _, {a, b} ->
        fa = residual.(a)
        fb = residual.(b)
        {b, b - fb * (b - a) / (fb - fa)}
      end)

    assert abs(residual.(draconic)) < 1.0e-10
    assert_in_delta one - mean(p, window(p, sc, t, draconic, 64), :a), 0.00484, 0.00005
  end
end
