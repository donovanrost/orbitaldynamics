defmodule Orbital.Evidence.ThirdBodyTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, Environment.AnalyticSun, Environment.Ephemeris}
  alias Orbital.Astro.ForceModels.{GravityField, ThirdBody}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}
  @dir Path.expand("../../priv/validation/external_truth/orekit_13_1_7_third_body", __DIR__)
  @epoch Epoch.new!(820_497_600, :tai)
  @positions [{6778.137, 100, 51}, {42164, 0, 0}, {7000, 0, 0}, {146_000, 126_000, 53000}]
  @velocities [{-0.3, 7.6, 0.81}, {0, 3.074, 0.03}, {0, 4.45, 8.89}, {0, 1, 0}]
  @source "NAIF gm_de440.tpc, BODYnnn_GM"

  setup_all do
    path =
      Path.expand("../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)

    {:ok, kernel} = Ephemeris.load(path)

    bodies =
      for {body, gm} <- [
            {:sun, 132_712_440_041.27942},
            {:moon, 4902.8001184575496},
            {:jupiter_barycenter, 126_712_764.09999998}
          ] do
        {:ok, pos} =
          Ephemeris.prepare(
            kernel,
            body,
            :earth,
            {Epoch.shift(@epoch, -1), Epoch.shift(@epoch, 30 * 86400 + 1)},
            axes: :eci_j2000,
            outputs: :position
          )

        {pos, gm, @source}
      end

    {:ok, field} =
      GravityField.Coefficients.load(Path.join(@dir, "../orekit_13_1_7_gravity_field/goce20.gfc"),
        degree: 20
      )

    {:ok, bodies: bodies, field: field}
  end

  defp scenario(i, duration) do
    state =
      StateVector.new!(
        Enum.at(@positions, i),
        Enum.at(@velocities, i),
        @epoch,
        Frame.earth_inertial_j2000()
      )

    Scenario.new!(:check, Spacecraft.new!(:sat, 100.0), state,
      duration_s: duration,
      output_step_s: duration / 2
    )
  end

  defp number(n) do
    {v, ""} = Float.parse(n)
    v
  end

  defp rows(name),
    do:
      File.read!(Path.join(@dir, name))
      |> String.split("\n", trim: true)
      |> Enum.map(&String.split(&1, ","))

  defp distance(a, b), do: Vector3.norm(Vector3.subtract(a, b))

  test "individual differential accelerations against Orekit", ctx do
    for [dt, i, j | xyz] <- rows("spots.csv") do
      s = scenario(String.to_integer(i), 1)
      body = Enum.at(ctx.bodies, String.to_integer(j))
      {:ok, p} = ThirdBody.prepare([body], s)

      a =
        ThirdBody.acceleration(
          p,
          @epoch.seconds_since_j2000 + number(dt),
          s.initial_state.position_km,
          nil,
          nil
        )

      reference = xyz |> Enum.map(&number/1) |> List.to_tuple()

      {pos, gm, _} = body

      tdb =
        Orbital.Astro.Environment.EphemerisTime.tdb(@epoch.seconds_since_j2000 + number(dt), :tai)

      range = Vector3.norm(Ephemeris.position(pos, tdb))
      absolute = distance(a, reference)

      if System.get_env("THIRD_BODY_METRICS"),
        do: IO.inspect({:spot_relative, j, absolute / Vector3.norm(reference)})

      # Absolute floor scales with each unsubtracted gravitational field.
      assert absolute <= 4.0e-15 * gm / (range * range) + 5.0e-11 * Vector3.norm(reference)
    end
  end

  test "multi-day trajectories, differential displacement and GEO STM against Orekit", ctx do
    grouped = Enum.group_by(rows("arcs.csv"), fn [i, on, cap | _] -> {i, on, cap} end)

    for i <- 0..2 do
      s = scenario(i, if(i == 0, do: 86400, else: 604_800))

      central =
        if i == 0,
          do:
            {GravityField, [field: ctx.field, body_frame: {:uniform_rotation, @epoch, 0.0, 0.0}]},
          else: {Numerical.Gravity, [degree: 2]}

      for factor <- [1, 2] do
        cap = div(if(i == 0, do: 30, else: 120), factor)

        solver =
          {Numerical.DOP853,
           [max_step_s: cap, abs_position_km: 1.0e-9, abs_velocity_km_s: 1.0e-12, rel: 1.0e-14]}

        deltas =
          for on <- 0..1 do
            forces =
              [central] ++ if(on == 1, do: [{ThirdBody, Enum.take(ctx.bodies, 2)}], else: [])

            {out, matrices} =
              if i == 1 and on == 1 do
                {:ok, augmented} = Numerical.propagate_variational(s, forces, solver, [])
                {augmented.trajectory, augmented.stm}
              else
                {:ok, trajectory} = Numerical.propagate(s, forces, solver)
                {trajectory, [[], [], []]}
              end

            refs = Map.fetch!(grouped, {to_string(i), to_string(on), to_string(cap)})

            for {state, matrix, [_, _, _, dt, _, x, y, z, vx, vy, vz | stm]} <-
                  Enum.zip([out.states, matrices, refs]) do
              assert state.epoch.seconds_since_j2000 == @epoch.seconds_since_j2000 + number(dt)
              residual = Vector3.subtract(state.position_km, {number(x), number(y), number(z)})
              error = Vector3.norm(residual)

              if System.get_env("THIRD_BODY_METRICS"),
                do: IO.inspect({i, on, cap, dt, error, out.assumptions.controller})

              assert error < 1.0e-6
              assert distance(state.velocity_km_s, {number(vx), number(vy), number(vz)}) < 1.0e-8

              assert length(matrix) == length(stm)

              if matrix != [] do
                residual =
                  Enum.zip_with(matrix, Enum.map(stm, &number/1), fn a, b ->
                    abs(a - b) / max(1, abs(b))
                  end)
                  |> Enum.max()

                if System.get_env("THIRD_BODY_METRICS"), do: IO.inspect({:stm, cap, dt, residual})
                assert residual < 2.0e-9
              end

              {state.position_km, residual}
            end
          end

        [off, on] = deltas

        for {{r0, d0}, {r1, d1}} <- Enum.zip(off, on) do
          differential = distance(d0, d1)
          displacement = distance(r0, r1)

          if System.get_env("THIRD_BODY_METRICS"),
            do: IO.inspect({:effect, i, cap, differential, displacement})

          assert differential <= 2.0e-8 + 2.0e-9 * displacement
        end
      end
    end
  end

  test "fleet shards use the same integration and bind their complete force configuration", ctx do
    [sun, moon | _] = ctx.bodies
    s = scenario(1, 3600)
    state = s.initial_state
    desc = Numerical.descriptor(s)

    config = fn bodies ->
      %{
        scenario: s,
        forces: [{Numerical.Gravity, []}, {ThirdBody, bodies}],
        integrator: {Numerical.DOP853, []}
      }
    end

    row = config.([sun, moon])

    run = fn row, first, count, options ->
      Numerical.propagate_many(desc, [row], [state], [{0, 0, first, count}], options)
    end

    assert {:ok, [{:ok, left}]} = run.(row, 0, 2, [])
    opts = [checkpoints: %{0 => left.checkpoint}]
    assert {:ok, [{:ok, right}]} = run.(row, 2, 1, opts)
    assert {:ok, trajectory} = Numerical.propagate(s, row.forces, row.integrator)
    assert left.states ++ right.states === trajectory.states
    {pos, gm, source} = sun

    path =
      Path.expand("../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)

    {:ok, k} = Ephemeris.load(path)

    {:ok, other} =
      Ephemeris.prepare(k, :sun, :earth, {Epoch.shift(@epoch, -1), Epoch.shift(@epoch, 4000)},
        axes: :eci_j2000,
        outputs: :position
      )

    for bodies <- [
          [moon, sun],
          [moon],
          [{pos, gm + 1, source}, moon],
          [{pos, gm, "other source"}, moon],
          [{other, gm, source}, moon]
        ] do
      assert {:ok, [{:error, :checkpoint_mismatch, nil}]} = run.(config.(bodies), 2, 1, opts)
    end

    for invalid <- [
          [],
          [sun, sun],
          [{pos, -1, source}],
          [{pos, gm, " "}],
          [{%{pos | axes: :icrf}, gm, source}],
          [{%{pos | observer: 301}, gm, source}]
        ] do
      assert {:error, :invalid_third_body_configuration} = ThirdBody.prepare(invalid, s)
    end

    {:ok, prepared} = ThirdBody.prepare([sun], s)
    assert byte_size(:erlang.term_to_binary(ThirdBody.binding(prepared))) < 512

    assert {:error, {:outside_ephemeris_coverage, 10, 399, _}} =
             ThirdBody.acceleration(prepared, 0, {1, 0, 0}, nil, nil)
  end

  test "coverage failure identifies the first uncovered endpoint before integration", ctx do
    [sun | _] = ctx.bodies
    {pos, _, _} = sun
    s = scenario(1, 3600)
    start = %{s.initial_state | epoch: Epoch.new!(pos.hi - 1800, :tdb)}

    row = %{
      scenario: %{s | initial_state: %{start | epoch: Epoch.new!(pos.lo, :tdb)}},
      forces: [{ThirdBody, [sun]}],
      integrator: {Numerical.RK4, []}
    }

    desc = Numerical.descriptor(row.scenario)
    stop = pos.hi + 1800

    assert {:error, {:outside_ephemeris_coverage, 10, 399, ^stop}} =
             ThirdBody.prepare([sun], %{s | initial_state: start})

    assert {:ok, [{:error, {:outside_ephemeris_coverage, 10, 399, ^stop}, nil}]} =
             Numerical.propagate_many(desc, [row], [start], [{0, 0, 0, 1}])

    analytic = %AnalyticSun{}

    for t <- [analytic.lo - 1, analytic.hi + 1] do
      assert {:error, {:outside_ephemeris_coverage, 10, 399, ^t}} =
               AnalyticSun.fetch(:sun_direction, tdb_seconds: t)
    end
  end

  test "UTC intervals are checked for each fleet item and queries use the item's epoch" do
    boundary = NaiveDateTime.diff(~N[2017-01-01 00:00:00], ~N[2000-01-01 12:00:00])
    s = scenario(1, 120)
    state = %{s.initial_state | epoch: Epoch.new!(boundary - 240, :utc)}
    s = %{s | initial_state: state}
    forces = [{ThirdBody, [{%AnalyticSun{}, 132_712_440_041.27942, @source}]}]
    row = %{scenario: s, forces: forces, integrator: {Numerical.RK4, []}}
    crossing = %{state | epoch: Epoch.new!(boundary - 60, :utc)}
    later = %{state | epoch: Epoch.new!(boundary + 60, :utc)}

    assert {:ok, [{:error, :utc_span_crosses_leap_second, nil}, {:ok, ok}]} =
             Numerical.propagate_many(Numerical.descriptor(s), [row], [crossing, later], [
               {0, 0, 0, 3},
               {1, 0, 0, 3}
             ])

    assert {:ok, scalar} =
             Numerical.propagate(%{s | initial_state: later}, forces, row.integrator)

    assert scalar.states === ok.states

    assert {:error, :utc_span_crosses_leap_second} =
             Numerical.propagate(%{s | initial_state: crossing}, forces, row.integrator)
  end

  test "GEO and Molniya state matrices agree with Richardson differences and preserve the symplectic form",
       ctx do
    for i <- [1, 2] do
      s = scenario(i, 3600)
      forces = [{Numerical.Gravity, [degree: 2]}, {ThirdBody, Enum.take(ctx.bodies, 2)}]
      solver = {Numerical.DOP853, [max_step_s: 30, rel: 1.0e-13]}
      {:ok, out} = Numerical.propagate_variational(s, forces, solver, [])
      matrix = List.last(out.stm)

      columns =
        for col <- 0..5 do
          delta = if col < 3, do: 0.05, else: 5.0e-5
          field = if col < 3, do: :position_km, else: :velocity_km_s

          perturbed = fn h ->
            state =
              Map.update!(s.initial_state, field, fn v ->
                j = rem(col, 3)
                put_elem(v, j, elem(v, j) + h)
              end)

            {:ok, tr} = Numerical.propagate(%{s | initial_state: state}, forces, solver)
            final = List.last(tr.states)
            Tuple.to_list(final.position_km) ++ Tuple.to_list(final.velocity_km_s)
          end

          [coarse, fine] =
            for h <- [delta, delta / 2],
                do: Enum.zip_with(perturbed.(h), perturbed.(-h), &((&1 - &2) / (2 * h)))

          richardson = Enum.zip_with(fine, coarse, &((4 * &1 - &2) / 3))
          column = matrix |> Enum.drop(col) |> Enum.take_every(6)

          residual =
            Enum.zip_with(column, richardson, fn a, b -> abs(a - b) / max(1, abs(a)) end)
            |> Enum.max()

          if System.get_env("THIRD_BODY_METRICS"), do: IO.inspect({:richardson, i, col, residual})
          assert residual < 3.0e-6

          column
        end

      for {u, i} <- Enum.with_index(columns), {v, j} <- Enum.with_index(columns) do
        omega =
          Enum.sum(
            for k <- 0..2,
                do: Enum.at(u, k) * Enum.at(v, k + 3) - Enum.at(u, k + 3) * Enum.at(v, k)
          )

        expected =
          cond do
            j == i + 3 -> 1
            i == j + 3 -> -1
            true -> 0
          end

        assert_in_delta omega, expected, 2.0e-8
      end
    end
  end

  test "analytic solar angle, range and thirty-day GEO displacement", ctx do
    points =
      for [t, x, y, z] <- tl(rows("solar_monthly.csv")) do
        ref = {number(x), number(y), number(z)}
        a = AnalyticSun.position(%AnalyticSun{}, number(t))

        {:math.atan2(Vector3.norm(Vector3.cross(a, ref)), Vector3.dot(a, ref)) * 180 / :math.pi(),
         abs(Vector3.norm(a) - Vector3.norm(ref))}
      end

    assert length(points) == 1801
    assert Enum.all?(points, fn {angle, range} -> angle < 0.01055 and range < 13929 end)
    [sun, moon | _] = ctx.bodies

    [a, b] =
      for pos <- [elem(sun, 0), %AnalyticSun{}] do
        {:ok, out} =
          Numerical.propagate(
            scenario(1, 30 * 86400),
            [{Numerical.Gravity, [degree: 2]}, {ThirdBody, [put_elem(sun, 0, pos), moon]}],
            {Numerical.DOP853, [max_step_s: 300]}
          )

        List.last(out.states).position_km
      end

    if System.get_env("THIRD_BODY_METRICS"), do: IO.inspect({:analytic_geo_km, distance(a, b)})
    assert distance(a, b) < 0.009
  end
end
