defmodule Orbital.Astro.Propagators.ScheduledBurnTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, StateCovariance}
  alias Orbital.Astro.Propagators.{ManeuverPlan, Numerical}
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Numerical.{DOP853, Gravity, Packed, RK4}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector, Vector3, Matrix}
  alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}

  @tight {DOP853,
          [rel: 1.0e-14, abs_position_km: 1.0e-12, abs_velocity_km_s: 1.0e-15, max_step_s: 40]}
  @gravity [{Gravity, [degree: 2]}]
  @drag @gravity ++ [{AtmosphericDrag, []}]
  defp epoch(t), do: Epoch.new!(t, :tdb)

  defp scenario(burns, radius \\ 6778.1363) do
    body = CentralBody.earth()

    state =
      StateVector.new!(
        {radius, 0.0, 0.0},
        {0.0, :math.sqrt(body.mu_km3_s2 / radius), 0.0},
        epoch(0.0),
        Frame.earth_inertial_j2000()
      )

    craft =
      Spacecraft.new!(:sat, 50.0, propellant_mass_kg: 50.0, area_m2: 4.0, drag_coefficient: 2.2)

    Scenario.new!(:transfer, craft, state,
      duration_s: 4200.0,
      output_step_s: 50.0,
      central_body: body,
      maneuvers: burns
    )
  end

  defp impulse(t, axes),
    do: ImpulsiveBurn.new!(:impulse, epoch(t), {0.015, 0.002, 0.001}, axes, isp_s: 300)

  defp finite(t, d, axes), do: FiniteBurn.new!(:finite, epoch(t), d, 12, 300, {1, 0, 0}, axes)

  defp state_vector(state),
    do: Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)

  test "matches independent Orekit impulsive, finite drag and geosynchronous arcs" do
    refs =
      File.read!(
        "../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_scheduled_burns/reference.csv"
      )
      |> String.split("\n", trim: true)
      |> tl()
      |> Enum.map(&String.split(&1, ","))

    for {name, s, forces} <- [
          {"impulse",
           scenario([
             impulse(300, :vnc),
             ImpulsiveBurn.new!(:second, epoch(1500), {0.001, 0.008, -0.001}, :inertial,
               isp_s: 300
             )
           ]), @gravity},
          {"finite", scenario([finite(300, 180, :vnc)]), @drag},
          {"geo",
           scenario(
             [FiniteBurn.new!(:finite, epoch(300), 3600, 1, 300, {0, 1, 0}, :vnc)],
             42164.0
           ), @gravity}
        ] do
      {:ok, arc} = Numerical.propagate(s, forces, @tight)
      {:ok, plan} = ManeuverPlan.compile(s)

      if name != "impulse" do
        selectors = for n <- [:start, :duration, :thrust], do: {:maneuver, :finite, n}

        {:ok, variation} =
          Numerical.propagate_variational(s, forces, @tight, parameters: selectors)

        lines =
          File.read!(
            "../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_scheduled_burns/partials.csv"
          )
          |> String.split("\n", trim: true)
          |> tl()

        for line <- lines, [^name, time, index | values] <- [String.split(line, ",")] do
          row = String.to_integer(index)
          matrix = Enum.at(variation.stm, div(String.to_integer(time), 50))
          actual = Enum.slice(matrix, row * 9 + 6, 3)

          for {a, v} <- Enum.zip(actual, values) do
            ref = String.to_float(v)

            assert_in_delta a,
                            ref,
                            2.0e-6 * max(abs(ref), 1.0),
                            inspect({name, time, row, a, ref})
          end
        end
      end

      for [^name, time | fields] <- refs do
        t = String.to_integer(time)
        [x, y, z, vx, vy, vz, m] = Enum.map(fields, &String.to_float/1)
        st = Enum.at(arc.states, div(t, 50))
        assert Vector3.norm(Vector3.subtract(st.position_km, {x, y, z})) < 1.0e-6
        assert Vector3.norm(Vector3.subtract(st.velocity_km_s, {vx, vy, vz})) < 1.0e-9
        assert_in_delta ManeuverPlan.mass_at(plan, t), m, 1.0e-9
      end
    end
  end

  test "an impulse inside a finite burn has its own propellant and equivalent delta-v" do
    s = scenario([finite(10, 100, :inertial), impulse(60, :rtn)])
    {:ok, plan} = ManeuverPlan.compile(s)
    [f, i] = plan.reports
    assert_in_delta f.propellant_used_kg, 1200 / (300 * 9.80665), 1.0e-13
    assert_in_delta f.propellant_used_kg + i.propellant_used_kg, 100 - f.mass_after_kg, 1.0e-13

    expected =
      300 * 9.80665 / 1000 * :math.log(100 / i.mass_before_kg * i.mass_after_kg / f.mass_after_kg)

    assert_in_delta f.delta_v_magnitude_km_s, expected, 1.0e-14

    assert {:error, :propellant_exhausted} =
             Numerical.propagate(
               %{s | spacecraft: %{s.spacecraft | propellant_mass_kg: 0}},
               @gravity,
               @tight
             )
  end

  defp perturb(s, axis, h) when is_integer(axis) do
    key = if axis < 3, do: :position_km, else: :velocity_km_s
    i = rem(axis, 3)
    update_in(s.initial_state, &Map.update!(&1, key, fn v -> put_elem(v, i, elem(v, i) + h) end))
  end

  defp perturb(s, {:maneuver, id, n}, h) do
    burns =
      Enum.map(s.maneuvers, fn
        %{id: ^id} = b when n in [:epoch, :start] ->
          %{b | epoch: Epoch.shift(b.epoch, h)}

        %{id: ^id} = b when n == :duration ->
          %{b | duration_s: b.duration_s + h}

        %{id: ^id} = b when n == :thrust ->
          %{b | thrust_n: b.thrust_n + h}

        %{id: ^id} = b ->
          {key, i} =
            case n do
              :dv_1 -> {:delta_v_km_s, 0}
              :dv_2 -> {:delta_v_km_s, 1}
              :dv_3 -> {:delta_v_km_s, 2}
              :dir_1 -> {:direction, 0}
              :dir_2 -> {:direction, 1}
              :dir_3 -> {:direction, 2}
            end

          Map.update!(b, key, fn v -> put_elem(v, i, elem(v, i) + h) end)

        b ->
          b
      end)

    %{s | maneuvers: burns}
  end

  defp difference(s, p, h, forces) do
    final = fn d ->
      {:ok, tr} = Numerical.propagate(perturb(s, p, d), forces, @tight)
      state_vector(List.last(tr.states))
    end

    Enum.zip_with(final.(h), final.(-h), &((&1 - &2) / (2 * h)))
  end

  test "Richardson checks all epoch state, impulse, thrust, direction and timing columns" do
    for axes <- [:inertial, :rtn, :vnc, :tnw, :lvlh] do
      s = scenario([impulse(140, axes), %{finite(100, 100, axes) | direction: {1, 2, 3}}])
      s = %{s | duration_s: 320, output_step_s: 320}

      ps =
        for(n <- [:dv_1, :dv_2, :dv_3, :epoch], do: {:maneuver, :impulse, n}) ++
          for n <- [:thrust, :start, :duration, :dir_1, :dir_2, :dir_3],
              do: {:maneuver, :finite, n}

      {:ok, result} = Numerical.propagate_variational(s, @drag, @tight, parameters: ps)
      jac = List.last(result.stm) |> Enum.chunk_every(6 + length(ps))

      for {p, j} <- Enum.with_index(Enum.to_list(0..5) ++ ps) do
        h =
          cond do
            is_integer(p) and p < 3 -> 0.1
            is_integer(p) -> 0.0001
            elem(p, 2) in [:dv_1, :dv_2, :dv_3] -> 0.00001
            true -> 0.01
          end

        coarse = difference(s, p, h, @drag)
        fine = difference(s, p, h / 2, @drag)

        for {{a, b}, row} <- Enum.with_index(Enum.zip(coarse, fine)) do
          expected = (4 * b - a) / 3
          actual = Enum.at(Enum.at(jac, row), j)

          assert_in_delta actual,
                          expected,
                          2.0e-6 * max(1, abs(expected)),
                          inspect({axes, p, row, actual, expected})
        end
      end
    end
  end

  defmodule FreeSpace do
    def prepare(_, _), do: {:ok, nil}
    def describe(_), do: %{}
    def acceleration(_, _, _, _, _), do: {0.0, 0.0, 0.0}
  end

  test "constant-flow centroid, rocket equation and convergence to an impulse" do
    isp = 300
    ve = isp * 9.80665 / 1000
    # Keep the mass ratio fixed while shrinking the duration.
    fraction = 0.20
    log_ratio = -:math.log(1 - fraction)
    dv = ve * log_ratio
    centroid = 1 / fraction - 1 / log_ratio

    for {forces, offset, order} <- [
          {[{FreeSpace, []}], centroid, :exact},
          {@gravity, 0.5, 1},
          {@gravity, centroid, 2}
        ] do
      b = ImpulsiveBurn.new!(:impulse, epoch(150), {0, dv, 0}, :inertial, isp_s: isp)
      base = %{scenario([b]) | duration_s: 300, output_step_s: 300}
      {:ok, imp} = Numerical.propagate(base, forces, @tight)
      goal = List.last(imp.states)

      errors =
        for duration <- [20, 10, 5] do
          burn =
            FiniteBurn.new!(
              :finite,
              epoch(150 - duration * offset),
              duration,
              100 * fraction * ve * 1000 / duration,
              isp,
              {0, 1, 0},
              :inertial
            )

          {:ok, tr} = Numerical.propagate(%{base | maneuvers: [burn]}, forces, @tight)
          st = List.last(tr.states)

          if order == :exact,
            do:
              assert_in_delta(
                elem(st.velocity_km_s, 1) - elem(base.initial_state.velocity_km_s, 1),
                dv,
                1.0e-12 * dv
              )

          Vector3.norm(Vector3.subtract(st.position_km, goal.position_km))
        end

      if order == :exact do
        assert Enum.max(errors) < 1.0e-9
      else
        for [a, b] <- Enum.chunk_every(errors, 2, 1, :discard),
            do: assert_in_delta(:math.log2(a / b), order, 0.12)
      end
    end
  end

  test "specific energy change agrees with first-order circular Gauss relation" do
    dv = 0.000001
    s = scenario([ImpulsiveBurn.new!(:raise, epoch(0), {0, dv, 0}, :rtn)])
    {:ok, tr} = Numerical.propagate(s, [{Gravity, []}], @tight)
    st = hd(tr.states)
    r = Vector3.norm(st.position_km)
    mu = s.central_body.mu_km3_s2
    a = 1 / (2 / r - Vector3.dot(st.velocity_km_s, st.velocity_km_s) / mu)
    expected = 2 * r * r * Vector3.norm(s.initial_state.velocity_km_s) * dv / mu
    assert_in_delta a - r, expected, 1.0e-6 * expected
  end

  test "packed fleet resumes inside thrust and binds per-item plan and mass" do
    for integrator <- [@tight, {RK4, [max_step_s: 5]}] do
      burns = [finite(20, 100, :rtn), impulse(75, :vnc)]
      s = %{scenario(burns) | duration_s: 150, output_step_s: 25}
      baseline = %{s | maneuvers: []}
      plan = %{maneuvers: burns, wet_mass_kg: 100.0, dry_mass_kg: 50.0}

      cfg = %{
        scenario: baseline,
        forces: @drag,
        integrator: integrator,
        parameters: [{:maneuver, :finite, :thrust}]
      }

      desc = Numerical.descriptor(s)
      opts = [outputs: [:state, :stm], plans: [plan], plan_indices: [0]]

      run = fn first, count, extra ->
        Numerical.propagate_many(
          desc,
          [cfg],
          [s.initial_state],
          [{0, 0, first, count}],
          Keyword.merge(opts, extra)
        )
      end

      {:ok, [{:ok, full}]} = run.(0, 7, [])

      {:ok, scalar} =
        Numerical.propagate_variational(s, @drag, integrator, parameters: cfg.parameters)

      assert full.states === scalar.trajectory.states
      assert full.stm === scalar.stm
      {:ok, [{:ok, half}]} = run.(0, 4, [])
      {:ok, [{:ok, tail}]} = run.(4, 3, checkpoints: %{0 => half.checkpoint})
      assert half.states ++ tail.states === full.states
      assert tail.checkpoint === full.checkpoint

      assert {:ok, [{:error, :checkpoint_mismatch, nil}]} =
               run.(4, 3,
                 checkpoints: %{0 => half.checkpoint},
                 plans: [%{plan | wet_mass_kg: 90}]
               )

      {:ok, states, work} = Packed.encode(desc, [s.initial_state], [{0, 0, 0, 7}])
      {:ok, result} = Packed.propagate_many(desc, [cfg], states, work, opts)
      assert result.checkpoints === [full.checkpoint]
    end
  end

  test "deterministic covariance at an initial local impulse includes execution priors" do
    burn = impulse(0, :rtn)
    s = %{scenario([burn]) | duration_s: 5, output_step_s: 5}
    ps = for n <- [:dv_1, :dv_2, :dv_3], do: {:maneuver, :impulse, n}

    {:ok, prior} =
      Orbital.Astro.StateCovariance.ManeuverPrior.gates(burn, 0.0001, 0.001, 0.00001, 0.001)

    p =
      for i <- 0..8 do
        for j <- 0..8 do
          cond do
            i >= 6 and j >= 6 -> prior |> Enum.at(i - 6) |> Enum.at(j - 6)
            i == j -> 1.0e-10
            true -> 0.0
          end
        end
      end

    {:ok, seed} = StateCovariance.new(s.initial_state, {:covariance, p}, ps)
    assert {:ok, res} = Numerical.propagate_covariance(s, @gravity, @tight, seed, [])
    {:ok, arc} = Numerical.propagate_variational(s, @gravity, @tight, parameters: ps)

    for {flat, c} <- Enum.zip(arc.stm, res.covariances) do
      j = Enum.chunk_every(flat, 9) ++ Enum.drop(Matrix.identity(9), 6)
      expected = Matrix.multiply(Matrix.multiply(j, p), Matrix.transpose(j))

      for {x, y} <- Enum.zip(List.flatten(expected), List.flatten(StateCovariance.matrix(c))),
          do: assert_in_delta(x, y, 1.0e-20)
    end

    assert {:error, :unsupported_maneuver_process_noise} =
             Numerical.propagate_covariance(s, @gravity, @tight, seed,
               parameter_walk: %{hd(ps) => {:random_walk, 1.0e-12}}
             )
  end

  test "Gates component covariance matches sampled longitudinal and transverse errors" do
    :rand.seed(:exsss, {3456, 9123, 1111})
    b = impulse(0, :rtn)
    v = Vector3.norm(b.delta_v_km_s)
    u = Vector3.scale(b.delta_v_km_s, 1 / v)
    w = Vector3.cross(u, {0, 0, 1})
    w = Vector3.scale(w, 1 / Vector3.norm(w))
    n = Vector3.cross(u, w)

    {:ok, expected} =
      Orbital.Astro.StateCovariance.ManeuverPrior.gates(b, 0.0002, 0.01, 0.0001, 0.005)

    cov =
      Enum.reduce(1..30000, Matrix.identity(3) |> Enum.map(fn _ -> [0.0, 0.0, 0.0] end), fn _,
                                                                                            sum ->
        scale = fn fixed, relative -> fixed * :rand.normal() + v * relative * :rand.normal() end

        x =
          Vector3.add(
            Vector3.add(
              Vector3.scale(u, scale.(0.0002, 0.01)),
              Vector3.scale(w, scale.(0.0001, 0.005))
            ),
            Vector3.scale(n, scale.(0.0001, 0.005))
          )

        for {row, i} <- Enum.with_index(sum),
            do: for({a, j} <- Enum.with_index(row), do: a + elem(x, i) * elem(x, j) / 30000)
      end)

    for {x, y} <- Enum.zip(List.flatten(cov), List.flatten(expected)),
        do: assert_in_delta(x, y, 1.5e-9)
  end

  test "coincident events have stable order and ambiguous trigger derivatives fail" do
    a = finite(20, 20, :inertial)
    b = %{finite(40, 10, :vnc) | id: :next}
    i = impulse(40, :vnc)
    j = %{impulse(40, :rtn) | id: :second}
    s = scenario([b, i, a, j])
    {:ok, plan} = ManeuverPlan.compile(s)
    {_, event} = Enum.find(plan.events, fn {t, _} -> t == 40 end)

    assert Enum.map(event.actions, fn {k, b} -> {k, b.id} end) == [
             {:stop, :finite},
             {:impulse, :impulse},
             {:impulse, :second},
             {:start, :next}
           ]

    assert {:error, :ambiguous_maneuver_timing} =
             Numerical.propagate_variational(s, @gravity, @tight,
               parameters: [{:maneuver, :next, :start}]
             )

    assert {:error, :overlapping_finite_burns} =
             ManeuverPlan.compile(%{s | maneuvers: [a, %{b | epoch: epoch(39)}]})

    assert {:error, :undefined_mass_derivative} =
             Numerical.propagate_variational(
               %{s | maneuvers: [%{i | delta_v_km_s: {0, 0, 0}}]},
               @gravity,
               @tight,
               parameters: [{:maneuver, :impulse, :dv_1}]
             )
  end
end
