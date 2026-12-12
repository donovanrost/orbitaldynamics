defmodule Orbital.Astro.Propagators.VariationalAccuracyTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, ForceModels.AtmosphericDrag}
  alias Orbital.Astro.Propagators.Numerical
  alias Numerical.{DOP853, Gravity, RK4}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector, Vector3}

  defp scenario(e) do
    body = CentralBody.earth()
    a = 7000.0
    r = a * (1 - e)
    v = :math.sqrt(body.mu_km3_s2 * (1 + e) / r)
    time = 20 * :math.pi() * :math.sqrt(a * a * a / body.mu_km3_s2)

    state =
      StateVector.new!(
        {r, 0.0, 0.0},
        {0.0, v, 0.0},
        Epoch.new!(0, :tdb),
        Frame.earth_inertial_j2000()
      )

    craft = Spacecraft.new!(:sat, 100.0, area_m2: 4.0, drag_coefficient: 2.2)
    Scenario.new!(:orbit, craft, state, duration_s: time, output_step_s: time, central_body: body)
  end

  # Differentiate y(N*P(y0), y0) = y0. Specific orbital energy fixes the
  # period, so at N complete revolutions Phi = I - f(y0) (N grad P)^T.
  defp period_matrix(s) do
    mu = s.central_body.mu_km3_s2
    {r, _, _} = s.initial_state.position_km
    {_, v, _} = s.initial_state.velocity_km_s
    a = 1 / (2 / r - v * v / mu)
    energy_gradient = [mu / (r * r), 0.0, 0.0, 0.0, v, 0.0]
    flow = [0.0, v, 0.0, -mu / (r * r), 0.0, 0.0]

    for {f, i} <- Enum.with_index(flow), {g, j} <- Enum.with_index(energy_gradient) do
      if(i == j, do: 1.0, else: 0.0) - f * s.duration_s * 3 * a / mu * g
    end
  end

  defp blocks(actual, reference) do
    for rows <- [0..2, 3..5], cols <- [0..2, 3..5] do
      indices = for i <- rows, j <- cols, do: 6 * i + j
      delta = Enum.map(indices, &abs(Enum.at(actual, &1) - Enum.at(reference, &1)))
      scale = Enum.map(indices, &abs(Enum.at(reference, &1)))
      Enum.max(delta) / max(1.0, Enum.max(scale))
    end
  end

  defp symplectic(matrix, mu) do
    tu = :math.sqrt(7000.0 ** 3 / mu)

    phi = fn i, j ->
      factor =
        cond do
          i < 3 and j >= 3 -> 1 / tu
          i >= 3 and j < 3 -> tu
          true -> 1.0
        end

      Enum.at(matrix, i * 6 + j) * factor
    end

    absolute =
      for i <- 0..5, j <- 0..5 do
        omega =
          Enum.sum(for k <- 0..2, do: phi.(k, i) * phi.(k + 3, j) - phi.(k + 3, i) * phi.(k, j))

        expected =
          cond do
            j - i == 3 -> 1.0
            i - j == 3 -> -1.0
            true -> 0.0
          end

        abs(omega - expected)
      end
      |> Enum.max()

    magnitude = for(i <- 0..5, j <- 0..5, do: abs(phi.(i, j))) |> Enum.max()
    {absolute, magnitude, absolute / max(1.0, magnitude * magnitude)}
  end

  test "ten-revolution Kepler derivative and conservative symplectic residual" do
    tight =
      {DOP853,
       [rel: 1.0e-14, abs_position_km: 1.0e-12, abs_velocity_km_s: 1.0e-15, max_step_s: 20.0]}

    for e <- [0.0, 0.1, 0.7] do
      s = scenario(e)
      ref = period_matrix(s)
      {:ok, result} = Numerical.propagate_variational(s, [{Gravity, []}], tight, [])
      phi = List.last(result.stm)
      errors = blocks(phi, ref)
      {absolute, _, scaled} = residual = symplectic(phi, s.central_body.mu_km3_s2)

      if System.get_env("STM_METRICS") do
        for {name, integrator} <- [{"default", {DOP853, []}}, {"rk4", {RK4, [max_step_s: 5]}}] do
          {:ok, other} = Numerical.propagate_variational(s, [{Gravity, []}], integrator, [])
          IO.inspect({name, e, blocks(List.last(other.stm), ref)})
        end

        IO.inspect({:tight, e, errors, residual, symplectic(ref, s.central_body.mu_km3_s2)})
      end

      assert Enum.max(errors) <= 1.0e-7
      assert scaled <= 1.0e-9
      if e <= 0.1, do: assert(absolute <= 1.0e-9)
    end

    s = scenario(0.0)
    {:ok, j2} = Numerical.propagate_variational(s, [{Gravity, [degree: 2]}], tight, [])
    {absolute, _, scaled} = residual = symplectic(List.last(j2.stm), s.central_body.mu_km3_s2)
    if System.get_env("STM_METRICS"), do: IO.inspect({:j2, residual})
    assert absolute < 1.0e-9 and scaled < 1.0e-9
  end

  defp perturb(s, axis, delta) when axis < 6 do
    state = s.initial_state
    key = if axis < 3, do: :position_km, else: :velocity_km_s
    i = rem(axis, 3)
    vec = Map.fetch!(state, key)
    %{s | initial_state: Map.put(state, key, put_elem(vec, i, elem(vec, i) + delta))}
  end

  defp perturb(s, 6, delta),
    do: %{
      s
      | spacecraft: %{s.spacecraft | drag_coefficient: s.spacecraft.drag_coefficient + delta}
    }

  defp final(s, forces, integrator) do
    {:ok, trajectory} = Numerical.propagate(s, forces, integrator)
    state = List.last(trajectory.states)
    Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)
  end

  test "fixed numerical flow and drag parameter agree with perturbed trajectories" do
    s = scenario(0)
    s = %{s | duration_s: 600.0, output_step_s: 600.0}

    forces = [
      {Gravity, [degree: 2]},
      {AtmosphericDrag,
       [
         atmosphere_provider:
           {Orbital.Astro.Environment.ExponentialAtmosphereProvider,
            [reference_density_kg_m3: 1.0e-8]}
       ]}
    ]

    for integrator <- [
          {RK4, [max_step_s: 10.0]},
          {DOP853, [initial_step_s: 10.0, max_step_s: 10.0]},
          {DOP853, []}
        ] do
      {:ok, result} =
        Numerical.propagate_variational(s, forces, integrator,
          parameters: [{:force, 1, :drag_coefficient}]
        )

      phi = List.last(result.stm)

      errors =
        for axis <- 0..6 do
          h =
            cond do
              axis < 3 -> 0.01
              axis < 6 -> 1.0e-5
              true -> 0.001
            end

          plus = final(perturb(s, axis, h), forces, integrator)
          minus = final(perturb(s, axis, -h), forces, integrator)
          expected = Enum.zip_with(plus, minus, &((&1 - &2) / (2 * h)))
          actual = phi |> Enum.drop(axis) |> Enum.take_every(7)

          Enum.zip(Enum.chunk_every(actual, 3), Enum.chunk_every(expected, 3))
          |> Enum.map(fn {a, b} ->
            Enum.max(Enum.zip_with(a, b, &abs(&1 - &2))) /
              max(1.0e-6, Enum.max(Enum.map(b, &abs/1)))
          end)
          |> Enum.max()
        end

      if System.get_env("STM_METRICS"), do: IO.inspect({integrator, errors})
      unless integrator == {DOP853, []}, do: assert(Enum.max(errors) < 1.0e-6)
    end
  end

  test "drag volume contraction agrees with the integral of the physical flow divergence" do
    s = %{scenario(0) | duration_s: 600.0, output_step_s: 5.0}
    reference_density = 1.0e-8

    provider =
      {Orbital.Astro.Environment.ExponentialAtmosphereProvider,
       [reference_density_kg_m3: reference_density]}

    forces = [{Gravity, [degree: 2]}, {AtmosphericDrag, [atmosphere_provider: provider]}]
    {:ok, result} = Numerical.propagate_variational(s, forces, {RK4, [max_step_s: 5.0]}, [])
    # The divergence of |u|u in three velocity dimensions is 4|u|.
    # Simpson integration uses independently sampled positions and velocities.
    traces =
      Enum.map(result.trajectory.states, fn state ->
        r = state.position_km
        h = Vector3.norm(r) - s.central_body.equatorial_radius_km
        rho = reference_density * :math.exp(-(h - 400.0) / 60.0)
        air = Vector3.cross({0.0, 0.0, 7.2921150e-5}, r)
        speed = Vector3.norm(Vector3.subtract(state.velocity_km_s, air))

        -2000.0 * s.spacecraft.drag_coefficient * s.spacecraft.area_m2 / s.spacecraft.dry_mass_kg *
          rho * speed
      end)

    integral =
      traces
      |> Enum.chunk_every(3, 2, :discard)
      |> Enum.map(fn [a, b, c] -> 5.0 / 3 * (a + 4 * b + c) end)
      |> Enum.sum()

    expected = :math.exp(integral)
    assert expected < 0.99999
    assert_in_delta determinant(Enum.chunk_every(List.last(result.stm), 6)), expected, 1.0e-10
  end

  defp empirical(s) do
    {:ok, w} =
      Orbital.Astro.ReferenceData.MsisWeather.constant(150, 150, {20, 50, 30, 10, 4, 4, 4})

    [
      atmosphere_provider:
        {Orbital.Astro.Environment.NRLMSISE00,
         [weather: w, body_frame: {:uniform_rotation, s.initial_state.epoch, 0.0, 7.292115e-5}]}
    ]
  end

  test "empirical drag volume contraction follows the time-integrated flow divergence" do
    s = %{scenario(0.02) | duration_s: 600.0, output_step_s: 5.0}
    opts = empirical(s)
    {:ok, p} = AtmosphericDrag.prepare(opts, s)
    forces = [{Gravity, [degree: 2]}, {AtmosphericDrag, opts}]
    {:ok, out} = Numerical.propagate_variational(s, forces, {RK4, [max_step_s: 5]}, [])

    samples =
      for state <- out.trajectory.states do
        {:ok, product} = AtmosphericDrag.evidence(p, state)
        -2000 * p.cd * p.area / p.mass * product.density_kg_m3 * product.relative_speed_km_s
      end

    integral =
      samples
      |> Enum.chunk_every(3, 2, :discard)
      |> Enum.map(fn [a, b, c] -> 5 / 3 * (a + 4 * b + c) end)
      |> Enum.sum()

    assert integral < 0

    assert_in_delta determinant(Enum.chunk_every(List.last(out.stm), 6)),
                    :math.exp(integral),
                    1.0e-10
  end

  defp determinant([[x]]), do: x

  defp determinant([row | rest]) do
    Enum.with_index(row)
    |> Enum.reduce(0.0, fn {x, j}, sum ->
      minor = Enum.map(rest, &List.delete_at(&1, j))
      sign = if rem(j, 2) == 0, do: 1, else: -1
      sum + sign * x * determinant(minor)
    end)
  end

  test "analytic local derivatives match Richardson differences for gravity and co-rotating drag" do
    s = scenario(0)

    states = [
      {{6650.0, 800.0, -1000.0}, {-1.0, 7.0, 2.5}},
      {{-3120.0, 5600.0, 2000.0}, {-5.4, -3.6, 2.1}},
      {{5040.0, -4090.0, 2480.0}, {3.1, 5.3, -4.2}}
    ]

    for {r, v} <- states,
        {module, opts} <- [
          {Gravity, []},
          {Gravity, [degree: 2]},
          {AtmosphericDrag, []},
          {AtmosphericDrag, empirical(s)}
        ] do
      {:ok, p} = module.prepare(opts, s)

      {p, params} =
        if module == AtmosphericDrag do
          {:ok, p, _} = module.prepare_partials(p, :analytic)
          {p, [:drag_coefficient]}
        else
          {p, []}
        end

      {_, dr, dv, dp} = module.partials(p, 0, r, v, nil, params)
      f = fn r, v -> module.acceleration(p, 0, r, v, nil) end

      for {matrix, x, step, fun} <- [{dr, r, 0.1, &f.(&1, v)}, {dv, v, 0.001, &f.(r, &1)}],
          matrix != nil do
        for i <- 0..2 do
          diff = fn h ->
            Vector3.scale(
              Vector3.subtract(
                fun.(put_elem(x, i, elem(x, i) + h)),
                fun.(put_elem(x, i, elem(x, i) - h))
              ),
              0.5 / h
            )
          end

          expected =
            Vector3.scale(Vector3.subtract(Vector3.scale(diff.(step / 2), 4), diff.(step)), 1 / 3)

          actual = {elem(matrix, i), elem(matrix, 3 + i), elem(matrix, 6 + i)}
          assert Vector3.norm(Vector3.subtract(expected, actual)) / Vector3.norm(actual) < 1.0e-8
        end
      end

      if module == AtmosphericDrag do
        [cd] = dp
        plus = module.acceleration(%{p | cd: p.cd + 0.01}, 0, r, v, nil)
        minus = module.acceleration(%{p | cd: p.cd - 0.01}, 0, r, v, nil)

        assert Vector3.norm(
                 Vector3.subtract(cd, Vector3.scale(Vector3.subtract(plus, minus), 50))
               ) < 1.0e-12 * Vector3.norm(cd)

        {_, _, _, [^cd]} = module.partials(%{p | cd: 0.0}, 0, r, v, nil, params)
        air = Vector3.cross({0.0, 0.0, p.rotation}, r)
        {_, gr, gv, [source]} = module.partials(p, 0, r, air, nil, params)
        assert Enum.all?(Tuple.to_list(gr) ++ Tuple.to_list(gv), &(&1 == 0))
        assert source == {0.0, 0.0, 0.0}
      end
    end
  end
end
