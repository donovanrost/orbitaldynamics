defmodule Orbital.Astro.Propagators.CovarianceTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, StateCovariance}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector}

  defp orbit do
    state =
      StateVector.new!({7000, 0, 0}, {0, 7.5, 1}, Epoch.new!(0), Frame.earth_inertial_j2000())

    Scenario.new!(:covariance, Spacecraft.new!(:sat, 100), state,
      duration_s: 600,
      output_step_s: 60
    )
  end

  @integrator {Numerical.DOP853, [max_step_s: 30, retain_steps: 100]}
  @forces [{Numerical.Gravity, [degree: 2]}]

  test "a correlated, rank-deficient seed survives rotating coordinates and dense sampling" do
    s = orbit()
    g = Matrix.identity(6) |> List.replace_at(1, [1, 0, 0, 0, 0, 0])
    p = Matrix.covariance(g)
    assert {:ok, c} = StateCovariance.new(s.initial_state, {:covariance, p})
    assert StateCovariance.matrix(c) == p

    assert {:ok, local} =
             StateCovariance.to_local(c, s.initial_state, :rtn, :rotating, {-0.008, 0, 0})

    assert {:ok, back} = StateCovariance.from_local(local, s.initial_state, {-0.008, 0, 0})
    close(StateCovariance.matrix(back), p, 1.0e-14)

    assert {:ok, r} =
             Numerical.propagate_covariance(s, @forces, @integrator, c, times: [0, 183, 600])

    assert {:ok, q} = Numerical.covariance_at(r, 183)
    close(StateCovariance.matrix(q), StateCovariance.matrix(Enum.at(r.covariances, 1)), 1.0e-13)
    assert {:error, :outside_covariance_coverage} = Numerical.covariance_at(r, 601)
  end

  test "adding a sample does not split the anchored RIC noise process" do
    s = orbit()

    {:ok, c} =
      StateCovariance.new(s.initial_state, {:factor, Matrix.diagonal(List.duplicate(0.0, 6))})

    opts = [process_noise: {:snc, [frame: :ric, psd: {1.0e-12, 2.0e-12, 0}]}, noise_step_s: 45]

    assert {:ok, a} =
             Numerical.propagate_covariance(
               s,
               @forces,
               @integrator,
               c,
               [times: [123, 600]] ++ opts
             )

    assert {:ok, b} =
             Numerical.propagate_covariance(
               s,
               @forces,
               @integrator,
               c,
               [times: [7, 123, 600]] ++ opts
             )

    [mid, last] = a.covariances
    assert {:ok, dense} = Numerical.covariance_at(b, 123)
    close(StateCovariance.matrix(mid), StateCovariance.matrix(dense), 1.0e-14)
    close(StateCovariance.matrix(last), StateCovariance.matrix(List.last(b.covariances)), 1.0e-14)
  end

  test "impossible cross-covariance on a null axis is rejected" do
    p = Matrix.identity(6) |> List.replace_at(0, [0, 1, 0, 0, 0, 0])

    assert {:error, :invalid_covariance} =
             StateCovariance.new(orbit().initial_state, {:covariance, p})
  end

  test "white acceleration factor gives the integrated free-flight covariance" do
    alias Orbital.Astro.StateCovariance.ProcessNoise
    dt = 12.0
    {:ok, spec} = ProcessNoise.build({:snc, [frame: :inertial, psd: {0.1, 0, 0}]}, %{}, [])
    {:ok, g} = ProcessNoise.factor(spec, dt, nil, Matrix.identity(6))
    p = Matrix.covariance(g)
    assert_in_delta p |> hd() |> hd(), 0.1 * dt ** 3 / 3, 1.0e-13
    assert_in_delta Enum.at(hd(p), 3), 0.1 * dt ** 2 / 2, 1.0e-14
    assert_in_delta Enum.at(Enum.at(p, 3), 3), 0.1 * dt, 1.0e-15
  end

  test "local RIC noise converges on a J2 orbit independently of off-grid RK outputs" do
    s = orbit()

    {:ok, c} =
      StateCovariance.new(s.initial_state, {:factor, Matrix.diagonal(List.duplicate(0.0, 6))})

    int = {Numerical.RK4, [max_step_s: 10]}

    run = fn step, times ->
      {:ok, r} =
        Numerical.propagate_covariance(s, @forces, int, c,
          process_noise: {:snc, [frame: :ric, psd: {0.001, 0.0001, 0.00001}]},
          noise_step_s: step,
          times: times
        )

      StateCovariance.matrix(List.last(r.covariances))
    end

    reference = run.(1, [600])

    err = fn p ->
      Enum.zip_with(List.flatten(p), List.flatten(reference), &abs(&1 - &2)) |> Enum.max()
    end

    coarse = run.(60, [600])
    assert coarse == run.(60, [11, 77, 600])
    assert err.(run.(30, [600])) < 0.55 * err.(coarse)
  end

  @tag :integration
  @tag timeout: :infinity
  test "one-day RIC noise and Cd walk agree with identity-restarted minute arcs" do
    forces = @forces ++ [{Orbital.Astro.ForceModels.AtmosphericDrag, []}]
    craft = Spacecraft.new!(:craft, 100, area_m2: 1, drag_coefficient: 2.2)
    s = Scenario.new!(:day, craft, orbit().initial_state, duration_s: 86400, output_step_s: 60)
    id = {:force, 1, :drag_coefficient}
    factor = Matrix.diagonal([0.01, 0.012, 0.008, 0.00001, 0.000012, 0.000008, 0.02])
    {:ok, seed} = StateCovariance.new(s.initial_state, {:factor, factor}, [id])

    opts = [
      process_noise: {:snc, [frame: :ric, psd: {1.0e-12, 2.0e-12, 5.0e-13}]},
      parameter_walk: %{id => {:random_walk, 1.0e-9}},
      noise_step_s: 60
    ]

    int = {Numerical.RK4, [max_step_s: 10]}
    {:ok, full} = Numerical.propagate_covariance(s, forces, int, seed, opts)
    segment = %{s | duration_s: 60, output_step_s: 60}

    {_, _, max_error} =
      Enum.reduce(tl(full.covariances), {s.initial_state, seed, 0.0}, fn sample,
                                                                         {state, prior, worst} ->
        {:ok, arc} =
          Numerical.propagate_covariance(
            %{segment | initial_state: state},
            forces,
            int,
            prior,
            opts
          )

        ref = List.last(arc.covariances)
        p = StateCovariance.matrix(ref)
        diag = Matrix.diag(p)

        residuals =
          for {row, i} <- Enum.with_index(StateCovariance.matrix(sample)),
              {v, j} <- Enum.with_index(row),
              do:
                abs(v - Enum.at(Enum.at(p, i), j)) /
                  :math.sqrt(Enum.at(diag, i) * Enum.at(diag, j))

        {List.last(arc.trajectory.states), ref, max(worst, Enum.max(residuals))}
      end)

    IO.inspect(max_error, label: "one-day local transition covariance normalized maximum")
    assert max_error <= 1.0e-8
  end

  defp close(a, b, tol) do
    for {r, i} <- Enum.with_index(a), {x, j} <- Enum.with_index(r) do
      bound = max(1.0e-30, :math.sqrt(Enum.at(Enum.at(b, i), i) * Enum.at(Enum.at(b, j), j)))
      assert_in_delta x, Enum.at(Enum.at(b, i), j), tol * bound
    end
  end
end
