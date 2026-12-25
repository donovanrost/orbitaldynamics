defmodule Orbital.Evidence.GravityFieldTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, EarthOrientation.Series, EarthOrientation.Timeline}
  alias Orbital.Astro.ForceModels.GravityField
  alias GravityField.Coefficients
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}
  @dir Path.expand("../../priv/validation/external_truth/orekit_13_1_7_gravity_field", __DIR__)
  Code.require_file("synthetic.exs", @dir)

  setup_all do
    bytes = SyntheticGravity.gfc(120)

    b = Orbital.Evidence.Truth.load!("truth.orekit.gravity_field")

    assert Orbital.Artifact.Encoding.sha256_hex(bytes) ==
             Orbital.Artifact.Dataset.Bundle.input_digest!(b, "synthetic.gfc")

    epoch = Epoch.new!(NaiveDateTime.diff(~N[2024-04-12 12:00:00], ~N[2000-01-01 12:00:00]), :utc)

    state =
      StateVector.new!(
        {6778.137, 100.0, 51.0},
        {-0.3, 7.6, 0.81},
        epoch,
        Frame.earth_inertial_j2000()
      )

    scenario =
      Scenario.new!(:gravity, Spacecraft.new!(:sat, 100.0), state,
        duration_s: 21600.0,
        output_step_s: 1800.0
      )

    backends =
      case System.get_env("ORBITAL_GRAVITY_NIF") do
        nil ->
          [:elixir]

        path ->
          :ok = GravityField.Native.load(path)
          [:elixir, :native]
      end

    {:ok, bytes: bytes, scenario: scenario, backends: backends}
  end

  defp rows(name),
    do:
      File.read!(Path.join(@dir, name))
      |> String.split("\n", trim: true)
      |> Enum.map(&String.split(&1, ","))

  defp numbers(xs),
    do:
      Enum.map(xs, fn x ->
        {v, ""} = Float.parse(x)
        v
      end)

  defp norm(xs), do: :math.sqrt(Enum.sum(Enum.map(xs, &(&1 * &1))))
  defp distance(a, b) when length(a) == length(b), do: norm(Enum.zip_with(a, b, &Kernel.-/2))

  test "body-fixed perturbation and Hessian against Orekit differentiation", ctx do
    groups = Enum.group_by(rows("spot.csv"), &hd/1)
    assert Enum.sort(Map.keys(groups)) == ~w(120 20 70 goce)

    for backend <- ctx.backends, {n, points} <- groups do
      assert length(Enum.uniq_by(points, &Enum.slice(&1, 1, 3))) == 21

      {:ok, f} =
        if n == "goce",
          do: Coefficients.load(Path.join(@dir, "goce20.gfc"), degree: 20),
          else: Coefficients.parse(ctx.bytes, degree: String.to_integer(n))

      # Orekit's gradient excludes Newtonian attraction.
      f = %{f | terms: Map.put(f.terms, {0, 0}, {0.0, 0.0})}

      {:ok, p} =
        GravityField.prepare(
          [
            backend: backend,
            field: f,
            body_frame: {:uniform_rotation, ctx.scenario.initial_state.epoch, 0, 0}
          ],
          ctx.scenario
        )

      for [_ | row] <- points do
        [x, y, z | reference] = numbers(row)
        {ra, rh} = Enum.split(reference, 3)
        {a, h, nil, []} = GravityField.partials(p, 0, {x, y, z}, nil, nil, [])
        assert distance(Tuple.to_list(a), ra) / norm(ra) < 1.0e-12
        assert distance(Tuple.to_list(h), rh) / norm(rh) < 1.0e-10
      end
    end
  end

  test "six-hour rotating-field trajectory and STM against Orekit", ctx do
    s = ctx.scenario
    epoch = s.initial_state.epoch
    eop = Path.expand("../orekit_13_1_7_itrf_eop_mission_baseline/finals2000A.all", @dir)
    {:ok, series} = Series.parse(File.read!(eop), column_set: :bulletin_b, subdaily: [])

    {:ok, timeline} =
      Timeline.prepare(series, epoch, Epoch.add(epoch, 21600))

    groups = Enum.group_by(rows("orbit.csv"), fn [n, frame | _] -> {n, frame} end)
    assert Enum.sort(Map.keys(groups)) == [{"20", "uniform"}, {"70", "iers"}, {"70", "uniform"}]

    for backend <- ctx.backends, {{degree, frame}, points} <- groups do
      {:ok, f} = Coefficients.parse(ctx.bytes, degree: String.to_integer(degree))

      orientation =
        if frame == "iers",
          do: {:iers, timeline},
          else: {:uniform_rotation, epoch, 0.0, 7.292115e-5}

      forces = [{GravityField, [backend: backend, field: f, body_frame: orientation]}]

      solver =
        {Numerical.DOP853,
         [max_step_s: 60, abs_position_km: 1.0e-9, abs_velocity_km_s: 1.0e-12, rel: 1.0e-14]}

      {states, matrices} =
        if degree == "20" do
          {:ok, out} = Numerical.propagate_variational(s, forces, solver, [])
          assert out.trajectory.assumptions.partials == [:analytic]
          {out.trajectory.states, out.stm}
        else
          {:ok, out} = Numerical.propagate(s, forces, solver)
          {out.states, List.duplicate([], length(out.states))}
        end

      if degree == "70" and backend == :elixir do
        {mod, opts} = solver
        {:ok, tight} = Numerical.propagate(s, forces, {mod, Keyword.put(opts, :max_step_s, 10)})
        tight_ref = rows("tight.csv") |> Enum.filter(fn [_, f | _] -> f == frame end)
        assert length(tight_ref) == length(points)

        for {a, b, [_, _, epoch | coarse], [_, _, epoch | fine]} <-
              Enum.zip([states, tight.states, points, tight_ref]) do
          # km. The three legs bound the ordinary cross-code difference by
          # the triangle inequality. The matched-frame control is tighter.
          ra = numbers(Enum.take(coarse, 3))
          rb = numbers(Enum.take(fine, 3))
          assert distance(Tuple.to_list(a.position_km), Tuple.to_list(b.position_km)) < 9.5e-7
          assert distance(ra, rb) < 2.0e-9

          assert distance(Tuple.to_list(b.position_km), rb) <
                   if(frame == "iers", do: 2.0e-8, else: 5.0e-9)
        end
      end

      assert length(points) == length(states)

      for {state, matrix, [_, _, t | row]} <- Enum.zip([states, matrices, points]) do
        assert Epoch.to_seconds(state.epoch) == Epoch.to_seconds(epoch) + String.to_integer(t)
        [x, y, z, vx, vy, vz | ref] = numbers(row)
        assert distance(Tuple.to_list(state.position_km), [x, y, z]) < 1.0e-6
        assert distance(Tuple.to_list(state.velocity_km_s), [vx, vy, vz]) < 2.0e-9

        if matrix != [] do
          # Phi transpose J Phi = J for Cartesian position and velocity.
          cols = columns(matrix)

          for {u, i} <- Enum.with_index(cols), {v, j} <- Enum.with_index(cols) do
            symplectic =
              Enum.sum(
                for k <- 0..2,
                    do: Enum.at(u, k) * Enum.at(v, k + 3) - Enum.at(u, k + 3) * Enum.at(v, k)
              )

            expected =
              cond do
                i < 3 and j == i + 3 -> 1
                i >= 3 and j == i - 3 -> -1
                true -> 0
              end

            assert abs(symplectic - expected) < 2.0e-7
          end
        end

        assert length(matrix) == length(ref)

        for {column, expected} <- Enum.zip(columns(matrix), columns(ref)) do
          assert distance(column, expected) < 1.0e-8 * max(1.0, norm(expected))
        end
      end
    end
  end

  test "Richardson position differences recover the rotated analytic Hessian", ctx do
    {:ok, f} = Coefficients.load(Path.join(@dir, "goce20.gfc"), degree: 20)
    frame = {:uniform_rotation, ctx.scenario.initial_state.epoch, 0.37, 7.292115e-5}
    {:ok, p} = GravityField.prepare([field: f, body_frame: frame], ctx.scenario)
    r = ctx.scenario.initial_state.position_km
    t = Epoch.to_seconds(ctx.scenario.initial_state.epoch) + 75
    {_, h, nil, []} = GravityField.partials(p, t, r, nil, nil, [])

    for j <- 0..2 do
      central = fn step ->
        acc = fn ds ->
          GravityField.acceleration(p, t, put_elem(r, j, elem(r, j) + ds), nil, nil)
          |> Tuple.to_list()
        end

        Enum.zip_with(acc.(step), acc.(-step), fn a, b -> (a - b) / (2 * step) end)
      end

      fd = Enum.zip_with(central.(0.5), central.(1.0), fn a, b -> (4 * a - b) / 3 end)
      assert distance(fd, for(i <- 0..2, do: elem(h, i * 3 + j))) < 6.0e-16
    end
  end

  test "propagated STM columns agree with paired perturbed orbits", ctx do
    s = %{ctx.scenario | duration_s: 600.0, output_step_s: 600.0}
    state = s.initial_state
    {:ok, f} = Coefficients.load(Path.join(@dir, "goce20.gfc"), degree: 20)

    forces = [
      {GravityField, [field: f, body_frame: {:uniform_rotation, state.epoch, 0.37, 7.292115e-5}]}
    ]

    solver =
      {Numerical.DOP853,
       [max_step_s: 30, abs_position_km: 1.0e-9, abs_velocity_km_s: 1.0e-12, rel: 1.0e-14]}

    {:ok, out} = Numerical.propagate_variational(s, forces, solver, [])
    columns = columns(List.last(out.stm))

    for {column, j} <- Enum.with_index(columns) do
      {key, delta} = if j < 3, do: {:position_km, 0.05}, else: {:velocity_km_s, 5.0e-5}
      axis = rem(j, 3)

      perturbed = fn step ->
        start = Map.update!(state, key, fn v -> put_elem(v, axis, elem(v, axis) + step) end)
        {:ok, traj} = Numerical.propagate(%{s | initial_state: start}, forces, solver)
        final = List.last(traj.states)
        Tuple.to_list(final.position_km) ++ Tuple.to_list(final.velocity_km_s)
      end

      diff =
        Enum.zip_with(perturbed.(delta), perturbed.(-delta), fn a, b -> (a - b) / (2 * delta) end)

      assert distance(diff, column) < 2.0e-8 * norm(column)
    end
  end

  test "degree-360 equator and poles against 70-digit scalar potential derivatives", ctx do
    terms = for m <- [0, 1, 2, 360], into: %{}, do: {{360, m}, {(m + 1) * 1.0e-9, -m * 1.0e-10}}
    alias Orbital.Astro.ForceModels.GravityField.Kernel, as: FieldKernel
    k = FieldKernel.prepare(terms, 360, 360, 6378.1363, 398_600.4415)

    points = rows("oracle.csv")
    assert length(Enum.uniq_by(points, &Enum.take(&1, 3))) == 4

    kernels =
      Enum.map(ctx.backends, fn
        :elixir -> {FieldKernel, k}
        :native -> {GravityField.Native, GravityField.Native.pack(k)}
      end)

    for {mod, table} <- kernels, row <- points do
      [x, y, z | ref] = numbers(row)
      {a, b, c, xx, xy, xz, yy, yz} = mod.partials(table, {x, y, z})
      {ra, rh} = Enum.split(ref, 3)
      assert distance([a, b, c], ra) / norm(ra) < 2.0e-11
      assert distance([xx, xy, xz, xy, yy, yz, xz, yz, -xx - yy], rh) / norm(rh) < 2.0e-11
    end
  end

  defp columns([]), do: []

  defp columns(matrix),
    do: matrix |> Enum.chunk_every(6) |> Enum.zip() |> Enum.map(&Tuple.to_list/1)
end
