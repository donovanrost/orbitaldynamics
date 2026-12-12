defmodule Orbital.EstimationTest do
  use ExUnit.Case, async: true
  alias Orbital.{Astro.Scenario, Estimation}
  alias Orbital.Astro.{FrameTransform, EarthOrientation.Parameters, Propagators.Numerical}
  alias Orbital.Estimation.{GNSS, Matrix, Problem, Measurement}
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}
  alias Numerical.{Gravity, DOP853}

  defp scenario(duration \\ 600) do
    state =
      StateVector.new!(
        {6800.0, 0.0, 0.0},
        {0.0, 7.5, 0.5},
        Epoch.new!(0, :tai),
        Frame.earth_inertial_j2000()
      )

    Scenario.new!(:fit, Spacecraft.new!(:sat, 100), state,
      duration_s: duration,
      output_step_s: 60
    )
  end

  defp guess(s) do
    state = s.initial_state

    %{
      s
      | initial_state: %{
          state
          | position_km: Vector3.add(state.position_km, {1, 0, 0}),
            velocity_km_s: Vector3.add(state.velocity_km_s, {0, 0.001, 0})
        }
    }
  end

  defp states(s, f) do
    {:ok, t} = Numerical.propagate(s, f, {DOP853, []})
    t.states
  end

  defp fix(s, c), do: GNSS.pv(s.epoch, s.frame, s.position_km, s.velocity_km_s, c)

  defp distance(a, b),
    do:
      Matrix.sub(Problem.state_vector(a), Problem.state_vector(b))
      |> Enum.map(&abs/1)
      |> Enum.max()

  test "irregular repeated offsets share samples and reject invalid grids" do
    s = scenario()
    f = [{Gravity, []}]
    {:ok, r} = Numerical.propagate_variational_at(s, f, {DOP853, []}, [0, 17.2, 17.2, 39])
    assert [_, x, x, _] = r.trajectory.states
    assert [_, m, m, _] = r.stm

    for ts <- [[], [-1], [601], [1, 0], [:bad]] do
      assert {:error, :invalid_sample_offsets} =
               Numerical.propagate_variational_at(s, f, {DOP853, []}, ts)
    end
  end

  test "correlated prior and observation give the analytic GLS posterior at the epoch" do
    s = scenario()
    c = GNSS.noise(0.3, 0.004, 0.7)
    obs = fix(s.initial_state, c)
    prior = %{mean: Problem.state_vector(guess(s).initial_state), covariance: c}

    {:ok, r} =
      Estimation.estimate(s, [{Gravity, []}], [obs],
        prior: prior,
        editing: false,
        output_epochs: [s.initial_state.epoch]
      )

    assert r.termination == :converged
    mean = Matrix.plus(prior.mean, obs.value) |> Enum.map(&(&1 / 2))
    assert Enum.all?(Matrix.sub(Problem.state_vector(r.state), mean), &(abs(&1) < 1.0e-12))

    for {a, b} <- Enum.zip(List.flatten(r.covariance), List.flatten(c)),
        do: assert_in_delta(a, b / 2, 1.0e-15)

    assert r.mapped_covariances[s.initial_state.epoch] == r.covariance
    pos = GNSS.position(obs.epoch, obs.frame, s.initial_state.position_km, GNSS.noise(0.3))
    assert {:error, :rank_deficient} = Estimation.estimate(s, [{Gravity, []}], [pos])

    assert {:error, :epoch_after_measurement} =
             Estimation.estimate(s, [{Gravity, []}], [%{obs | epoch: Epoch.shift(obs.epoch, -1)}])
  end

  test "ITRF GPS fixes and mixed inertial fixes recover two-body truth" do
    s = scenario()
    f = [{Gravity, []}]
    cov = GNSS.noise(0.003, 1.5e-5, 0.35)

    {:ok, eop} =
      Parameters.new(%{
        ut1_utc_s: 0.2,
        xp_arcsec: 0.1,
        yp_arcsec: -0.2,
        dx_mas: 0,
        dy_mas: 0,
        lod_s: 0.001
      })

    obs =
      Enum.with_index(states(s, f), fn st, i ->
        if rem(i, 2) == 0 do
          {:ok, t} = FrameTransform.prepare(st.frame, Frame.itrf(), st.epoch, eop)
          {r, v} = FrameTransform.Prepared.apply(t, st.position_km, st.velocity_km_s)
          GNSS.pv(Epoch.convert!(st.epoch, :gps), Frame.itrf(), r, v, cov)
        else
          fix(st, cov)
        end
      end)

    {:ok, r} = Estimation.estimate(guess(s), f, obs, frame_policy: eop)
    assert r.termination == :converged
    assert distance(r.state, s.initial_state) < 1.0e-7
    assert Enum.all?(r.residuals, &(&1.status == :accepted))
  end

  defmodule AreaForce do
    @behaviour Orbital.Astro.ForceModels.Force
    def prepare(_, s), do: {:ok, s.spacecraft.area_m2}
    def describe(_), do: %{estimable_parameters: [:area_m2], position_only: true}
    def acceleration(area, _, _, _, _), do: {area * 1.0e-5, 0.0, 0.0}

    def partials(area, t, r, v, stage, params) do
      {acceleration(area, t, r, v, stage), {0, 0, 0, 0, 0, 0, 0, 0, 0}, nil,
       for(:area_m2 <- params, do: {1.0e-5, 0, 0})}
    end
  end

  test "a custom force declares its estimable spacecraft field" do
    s = scenario()
    s = %{s | spacecraft: %{s.spacecraft | area_m2: 3.0}}
    f = [{AreaForce, []}]
    z = Enum.map(states(s, f), &fix(&1, GNSS.noise(0.001, 1.0e-5)))
    id = {:force, 0, :area_m2}
    trial = %{s | spacecraft: %{s.spacecraft | area_m2: 2.0}}
    assert {:ok, result} = Estimation.estimate(trial, f, z, force_parameters: [id])
    assert_in_delta result.parameters[id], 3.0, 1.0e-8

    assert {:error, :invalid_force_parameters} =
             Estimation.estimate(trial, f ++ f, z, force_parameters: [id])
  end

  test "a missing selected force coefficient fails before propagation" do
    s = scenario()
    f = [{Gravity, []}, {Orbital.Astro.ForceModels.SolarRadiationPressure, []}]
    obs = [fix(s.initial_state, GNSS.noise(0.003, 1.5e-5))]

    assert {:error, :invalid_force_parameters} =
             Estimation.estimate(s, f, obs,
               force_parameters: [{:force, 1, :solar_radiation_pressure_coefficient}]
             )
  end

  test "whole-fix editing, warmup and a consistent maximum-update result" do
    s = scenario()
    f = [{Gravity, []}]
    obs = Enum.map(states(s, f), &fix(&1, GNSS.noise(0.003, 1.5e-5)))
    [first | rest] = obs
    bad = %{first | value: List.update_at(first.value, 0, &(&1 + 0.03))}
    {:ok, r} = Estimation.estimate(guess(s), f, [bad | rest], warmup: 3)
    assert r.updates >= 3 and hd(r.residuals).status == :edited
    assert Enum.all?(tl(r.residuals), &(&1.status == :accepted))
    {:ok, limited} = Estimation.estimate(guess(s), f, obs, max_iterations: 1)
    assert limited.termination == :max_iterations
    assert limited.evaluations == 2

    assert hd(limited.residuals).raw ==
             Matrix.sub(first.value, Problem.state_vector(limited.state))
  end

  test "a clean fix excluded on the first editing pass returns after the gross error is removed" do
    s = scenario()
    o = fix(s.initial_state, GNSS.noise(0.001, 1.0e-5))
    bump = fn delta -> %{o | value: List.update_at(o.value, 0, &(&1 + delta))} end
    obs = [bump.(0.015), bump.(-0.002), %{o | enabled: false} | List.duplicate(o, 8)]
    {:ok, r} = Estimation.estimate(s, [{Gravity, []}], obs, thresholds: %{6 => 9.0})
    assert Enum.map(r.history, & &1.edited) |> Enum.take(3) == [0, 2, 1]
    assert Enum.map(Enum.take(r.residuals, 3), & &1.status) == [:edited, :accepted, :disabled]
  end

  defmodule Bias do
    @behaviour Measurement
    def prepare({epoch, value}, ctx),
      do:
        {:ok,
         %Measurement{
           epoch: epoch,
           epochs: [epoch],
           frame: ctx.state.frame,
           units: [:km],
           type: :biased_x,
           observed: [value],
           covariance: [[0.01]],
           parameters: %{bias: 0.0}
         }}

    def evaluate(m, states, params, lookup) do
      [t] = m.epochs
      {:error, :unsupported} = lookup.(t)

      {:ok,
       %{
         predicted: [elem(states[t].position_km, 0) + params.bias],
         state_partials: [{t, [[1, 0, 0, 0, 0, 0]]}],
         parameter_partials: %{bias: [1]}
       }}
    end
  end

  test "independently observed Cartesian position separates a measurement bias" do
    s = scenario()
    obs = [fix(s.initial_state, GNSS.noise(0.02, 0.001)), {Bias, {s.initial_state.epoch, 6802.0}}]
    {:ok, r} = Estimation.estimate(s, [{Gravity, []}], obs, editing: false)
    assert_in_delta r.parameters.bias, 2.0, 1.0e-12
    assert_in_delta List.last(List.last(r.covariance)), 0.0104, 1.0e-12
  end

  test "seeded correlated J2 fixes give consistent epoch and pooled residual covariance" do
    :rand.seed(:exsss, {104, 713, 239})
    s = scenario(300)
    f = [{Gravity, [degree: 2]}]
    truth = states(s, f)
    c = GNSS.noise(0.003, 1.5e-5, 0.5)
    {:ok, l} = Matrix.cholesky(c, 6)

    vals =
      for _ <- 1..100 do
        obs =
          for st <- truth do
            z = for _ <- 1..6, do: :rand.normal()
            noise = Enum.map(l, fn row -> Matrix.dot(row, Enum.take(z, length(row))) end)
            o = fix(st, c)
            %{o | value: Matrix.plus(o.value, noise)}
          end

        {:ok, r} = Estimation.estimate(guess(s), f, obs, editing: false)
        {:ok, root} = Matrix.cholesky(r.covariance, 6)

        err =
          Matrix.forward(
            root,
            Matrix.sub(Problem.state_vector(r.state), Problem.state_vector(s.initial_state))
          )

        {Matrix.dot(err, err), List.last(r.history).cost}
      end

    {nees, cost} = Enum.unzip(vals)
    # Two-sided 99% chi-square bounds, 600 and 3000 degrees of freedom.
    if System.get_env("OD_METRICS"),
      do:
        IO.inspect({Enum.sum(nees) / 100, Enum.sum(cost)},
          label: "mean NEES and pooled chi-square"
        )

    assert Enum.sum(nees) > 514.5289 and Enum.sum(nees) < 692.9816
    assert Enum.sum(cost) > 2804.2348 and Enum.sum(cost) < 3203.2779
  end
end
