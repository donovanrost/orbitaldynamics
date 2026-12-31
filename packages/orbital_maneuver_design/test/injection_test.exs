defmodule Orbital.ManeuverDesign.InjectionTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.Vector3
  alias Orbital.ManeuverDesign, as: MD
  alias MD.{Injection, PlanSpec}

  defp solve(name) do
    {problem, opts} = Injection.input(name)
    MD.solve(problem, opts)
  end

  test "the injected transfer reaches the opposite apsis with the expected mass" do
    {p, opts} = Injection.input(:transfer)
    assert {:ok, s} = MD.solve(p, opts)
    assert {:ok, _} = PlanSpec.validate(s.plan)
    r = 6378.1363 + 191.3411
    apogee = 6378.1363 + 35_781.34857
    dv = :math.sqrt(p.mu / r) * (:math.sqrt(2 * apogee / (r + apogee)) - 1)
    assert_in_delta s.plan["total_delta_v_km_s"], dv, 1.0e-8

    assert_in_delta hd(s.plan["burns"])["mass_after_kg"],
                    100 * :math.exp(-dv * 1000 / (300 * 9.80665)),
                    1.0e-6

    coast = :math.pi() * :math.sqrt(:math.pow((r + apogee) / 2, 3) / p.mu)

    assert {:ok, arc} =
             Numerical.propagate_at(%{p.scenario | maneuvers: s.burns}, p.forces, p.integrator, [
               coast
             ])

    assert_in_delta Vector3.norm(hd(arc.states).position_km), apogee, 1.0e-3
  end

  test "control, residual and bound history agrees with the pre-port reference" do
    reference =
      Path.expand("../../../examples/maneuver_targeting_consumer/src/reference.txt", __DIR__)
      |> File.stream!()
      |> Stream.drop(1)
      |> Enum.group_by(fn line -> hd(String.split(line)) end, fn line ->
        tl(String.split(line)) |> Enum.map(&JSON.decode!/1)
      end)

    for name <- [:transfer, :active] do
      assert {:ok, s} = solve(name)
      rows = Map.fetch!(reference, Atom.to_string(name))
      assert length(rows) == length(s.history) and s.metrics.evaluations == 7

      for {[t, n, residual, active], row} <- Enum.zip(rows, s.history) do
        assert_in_delta hd(row.controls), t, 1.0e-8
        assert_in_delta Enum.at(row.controls, 1, 0), n, 1.0e-8
        assert_in_delta hd(row.residuals), residual, 1.0e-5
        assert row.active_bounds == if(active == 1, do: [["TOI", :dv_3]], else: [])
      end

      assert Enum.all?(Enum.drop(s.history, -1), &(&1.rank == 1 and &1.alpha == 1.0))
    end
  end

  test "refusals distinguish fuel, bounds, rank, line search and iteration limit" do
    assert {:error, %{reason: {:infeasible_trial, :propellant_exhausted}, history: [_]}} =
             solve(:dry)

    assert {:error, %{reason: {:bound_stall, [["TOI", :dv_2]]}, history: rows}} = solve(:bound)
    assert List.last(rows).controls === [2]
    assert {:error, %{reason: {:rank_deficient, 0, [["TOI", :dv_2]]}}} = solve(:rank)
    assert {:error, %{reason: :line_search_stalled, history: [_]}} = solve(:stall)
    assert {:error, %{reason: :max_iterations, history: [_]}} = solve(:limit)
    assert {:ok, %{history: [_], metrics: %{evaluations: 1}}} = solve(:converged)
    assert {:ok, %{history: [first | _]}} = solve(:active)
    assert first.active_bounds == [["TOI", :dv_3]]
    assert first.rank == 1
  end

  test "invalid limits precede initial propagation and zero impulse has no mass derivative" do
    {p, _} = Injection.input(:dry)
    [burn] = p.scenario.maneuvers
    zero = %{burn | delta_v_km_s: {0, 0, 0}}
    problem = %{p | scenario: %{p.scenario | maneuvers: [zero]}}

    assert {:error, %{reason: :invalid_iteration_limit, history: []}} =
             MD.solve(problem, max_iterations: -1)

    assert {:error, %{reason: :undefined_mass_derivative, history: []}} = MD.solve(problem)
  end

  test "only the most recent failed evaluation determines the exhausted search reason" do
    {p, _} = Injection.input(:transfer)

    for reason <- [nil, false, :latest] do
      Process.put(:attempt, 0)
      goal = %{at: 60, quantity: {__MODULE__, reason}, target: 1, tolerance: 0.1}
      assert {:error, failure} = MD.solve(%{p | goals: [goal]})
      assert Process.get(:attempt) == 21
      expected = if reason, do: {:infeasible_trial, reason}, else: :line_search_stalled
      assert failure.reason == expected
    end
  end

  @behaviour MD.Goal
  @impl true
  def value_gradient(_, reason, _) do
    attempt = Process.get(:attempt)
    Process.put(:attempt, attempt + 1)

    case attempt do
      1 -> {:error, :earlier}
      3 -> {:error, reason}
      _ -> {:ok, 0.0, [0, 0, 0, 0, 1, 0]}
    end
  end
end
