defmodule Orbital.Estimation.OrekitTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation
  alias Orbital.Estimation.{GNSS, Problem}
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Spacecraft}

  alias Orbital.Astro.{
    Scenario,
    ForceModels.AtmosphericDrag,
    Environment.ExponentialAtmosphereProvider
  }

  alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity}

  @root Path.expand(
          "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_batch_pv",
          __DIR__
        )
  defp rows(name),
    do:
      File.stream!(Path.join(@root, name))
      |> Enum.map(fn line ->
        line |> String.trim() |> String.split(",") |> Enum.map(&String.to_float/1)
      end)

  test "Orekit fitted Cartesian state, drag coefficient, physical covariance and postfit WRMS" do
    frame = Frame.earth_inertial_j2000()
    epoch = Epoch.new!(0, :tdb)

    state =
      StateVector.new!(
        {5430.451399971074, 3341.0366293517154, 1814.0348806073055},
        {-4.44799687971329, 5.583595961411001, 3.031102296026622},
        epoch,
        frame
      )

    s =
      Scenario.new!(:leo, Spacecraft.new!(:sat, 100, area_m2: 8, drag_coefficient: 2.0), state,
        duration_s: 3600,
        output_step_s: 150
      )

    forces = [
      {Gravity, [degree: 2]},
      {AtmosphericDrag,
       [
         atmosphere_provider:
           {ExponentialAtmosphereProvider,
            [scale_height_km: 50.0, reference_density_kg_m3: 2.0e-11]}
       ]}
    ]

    obs =
      for [t, x, y, z, vx, vy, vz] <- rows("observations.csv"),
          do:
            GNSS.pv(
              Epoch.shift(epoch, t),
              frame,
              {x, y, z},
              {vx, vy, vz},
              GNSS.noise(0.003, 1.5e-5)
            )

    id = {:force, 1, :drag_coefficient}

    opts = [
      force_parameters: [id],
      editing: false,
      tolerance: 1.0e-7,
      integrator:
        {DOP853,
         [max_step_s: 10, rel: 1.0e-13, abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13]}
    ]

    {:ok, r} = Estimation.estimate(s, forces, obs, opts)

    prior = %{
      mean: Problem.state_vector(state) ++ [2.0],
      covariance: Matrix.diagonal([1, 1, 1, 1.0e-6, 1.0e-6, 1.0e-6, 0.25])
    }

    {:ok, batch} = Estimation.estimate(s, forces, obs, [prior: prior] ++ opts)

    {:ok, filter} =
      Orbital.Estimation.Filter.run(
        s,
        forces,
        obs,
        [covariance: prior.covariance, smoother: true] ++ Keyword.delete(opts, :tolerance)
      )

    {:ok, ukf} =
      Orbital.Estimation.Filter.run(
        s,
        forces,
        obs,
        [method: :unscented, covariance: prior.covariance, smoother: true] ++
          Keyword.delete(opts, :tolerance)
      )

    ukf_error = Orbital.Estimation.FilterReference.max_node_sigma(ukf, filter)

    if System.get_env("OD_METRICS"),
      do: IO.inspect(ukf_error, label: "UKF orekit_test max node sigma")

    assert ukf_error < 0.001

    noisy =
      [
        parameter_noise: %{id => {:random_walk, 1.0e-10}},
        noise_step_s: 10,
        covariance: prior.covariance,
        smoother: true
      ] ++ Keyword.delete(opts, :tolerance)

    {:ok, walk} = Orbital.Estimation.Filter.run(s, forces, obs, noisy)

    {:ok, sampled_walk} =
      Orbital.Estimation.Filter.run(s, forces, obs, [method: :unscented] ++ noisy)

    assert Orbital.Estimation.FilterReference.max_node_sigma(sampled_walk, walk) < 0.001

    {:ok, bundle} = Orbital.Estimation.Evidence.build(filter)

    {:ok, stored} =
      bundle.solution
      |> Orbital.Estimation.Evidence.encode()
      |> Orbital.Estimation.Evidence.decode()

    assert Orbital.Estimation.Evidence.Product.covariance(stored) ==
             Orbital.Estimation.Filter.Result.covariance(filter)

    first = hd(filter.nodes)
    sigma = Enum.map(Matrix.diag(batch.covariance), &:math.sqrt/1)
    dx = Matrix.sub(first.smoothed, Problem.state_vector(batch.state) ++ [batch.parameters[id]])
    state_error = Enum.zip_with(dx, sigma, fn d, v -> abs(d) / v end) |> Enum.max()

    cov_error =
      Orbital.Estimation.FilterReference.covariance_error(
        Orbital.Estimation.Filter.Result.covariance(first, :smoothed),
        batch.covariance
      )

    if System.get_env("OD_METRICS"),
      do: IO.inspect({state_error, cov_error}, label: "smoothed LEO batch comparison")

    assert state_error < 0.05 and cov_error < 0.01
    [expected | rest] = rows("fit.csv")
    {cov, [[wrms]]} = Enum.split(rest, 7)

    {:ok, evidence} = Orbital.Estimation.Evidence.build(r)

    {:ok, solution} =
      evidence.solution
      |> Orbital.Estimation.Evidence.encode()
      |> Orbital.Estimation.Evidence.decode()

    assert solution["state"] == Problem.state_vector(r.state)
    assert Orbital.Estimation.Evidence.Product.covariance(solution) == r.covariance

    assert solution["convergence"] |> List.last() |> Map.fetch!("wrms") ==
             List.last(r.history).wrms

    delta =
      Matrix.sub(Problem.state_vector(r.state) ++ [r.parameters[id]], expected)
      |> Enum.map(&abs/1)

    sigma = Matrix.diag(cov) |> Enum.map(&:math.sqrt/1)

    cov_error =
      for {row, i} <- Enum.with_index(r.covariance),
          {value, j} <- Enum.with_index(row),
          do: abs(value - Enum.at(Enum.at(cov, i), j)) / (Enum.at(sigma, i) * Enum.at(sigma, j))

    truth = [5429.451399971074, 3341.0366293517154, 1814.0348806073055]
    sigmas = Matrix.diag(r.covariance) |> Enum.map(&:math.sqrt/1)

    for {v, t, sigma} <- Enum.zip([Tuple.to_list(r.state.position_km), truth, sigmas]),
        do: assert(abs(v - t) < 3 * sigma)

    assert abs(r.parameters[id] - 2.4) < 3 * List.last(sigmas)
    assert r.termination == :converged
    assert Enum.max(Enum.take(delta, 3)) < 1.0e-6
    assert Enum.max(Enum.slice(delta, 3, 3)) < 1.0e-9
    assert List.last(delta) < 1.0e-6
    assert Enum.max(cov_error) < 1.0e-6
    assert_in_delta List.last(r.history).wrms, wrms, 1.0e-6

    if System.get_env("OD_METRICS"),
      do:
        IO.inspect({delta, Enum.max(cov_error), List.last(r.history).wrms - wrms},
          label: "Orekit differences"
        )
  end
end
