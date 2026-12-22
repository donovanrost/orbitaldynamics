defmodule Orbital.Astro.Propagators.DOP853Test do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Propagators.Numerical, Scenario}
  alias Numerical.{DOP853, Gravity, Packed, DenseEphemeris}
  alias DOP853.{Kernel, Tableau}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Spacecraft, Vector3}
  alias Orbital.Foundation.Maneuver.ImpulsiveBurn

  defp scenario(e, duration, cadence) do
    body = CentralBody.earth()
    a = 7000.0

    y =
      StateVector.new!(
        {a * (1 - e), 0.0, 0.0},
        {0.0, :math.sqrt(body.mu_km3_s2 / a * (1 + e) / (1 - e)), 0.0},
        Epoch.new!(850_000_000.0, :tdb),
        Frame.earth_inertial_j2000()
      )

    Scenario.new!(:kepler, Spacecraft.new!(:sat, 1.0), y,
      central_body: body,
      duration_s: duration,
      output_step_s: cadence
    )
  end

  defp propagate(s, opts), do: Numerical.propagate(s, [{Gravity, []}], {DOP853, opts})

  test "tableau row sums and quadrature moments" do
    for i <- 1..15 do
      sum = Tableau.coefficients(i) |> Enum.sum_by(&elem(&1, 1))
      assert_in_delta sum, Tableau.node(i), 1.0e-13
    end

    for k <- 0..7 do
      moment =
        Enum.sum_by(Tableau.coefficients(12), fn {i, b} -> b * :math.pow(Tableau.node(i), k) end)

      assert_in_delta moment, 1 / (k + 1), 1.0e-14
    end
  end

  test "one-step dense and global endpoint order for a time-dependent force" do
    # The exact solution of r'' = r + t is exp(t) - t.
    rhs = fn t, {x, _, _}, _ -> {x + t, 0.0, 0.0} end
    y0 = {{1.0, 0.0, 0.0}, {0.0, 0.0, 0.0}}
    {:ok, %{settings: opts}} = DOP853.prepare([])

    errors =
      for n <- [2, 4, 8] do
        h = 2 / n

        {final, mid} =
          Enum.reduce(0..(n - 1), {y0, nil}, fn i, {y, mid} ->
            k = Kernel.derivative(rhs, i * h, y)
            {next, ks, _} = Kernel.trial(rhs, i * h, y, h, k, opts)

            poly =
              Kernel.dense(
                rhs,
                i * h,
                y,
                h,
                next,
                Tuple.insert_at(ks, 12, Kernel.derivative(rhs, (i + 1) * h, next))
              )

            {next, mid || Kernel.evaluate(poly, 0.5)}
          end)

        {abs(elem(elem(final, 0), 0) - (:math.exp(2) - 2)),
         abs(elem(elem(mid, 0), 0) - (:math.exp(h / 2) - h / 2))}
      end

    for [{a, b}, {c, d}] <- Enum.chunk_every(errors, 2, 1, :discard) do
      assert a / c > 100
      assert b / d > 100
    end
  end

  test "Kepler propagation to apogee converges at forced step sizes for circular and eccentric cases" do
    period = 2 * :math.pi() * :math.sqrt(7000.0 ** 3 / CentralBody.earth().mu_km3_s2)

    for {e, n} <- [{0.0, 16}, {0.1, 28}, {0.7, 64}] do
      s = scenario(e, period / 2, period / 2)

      errors =
        for count <- [n, n * 2] do
          h = period / (2 * count)

          {:ok, tr} =
            propagate(s,
              initial_step_s: h,
              max_step_s: h,
              abs_position_km: 100.0,
              abs_velocity_km_s: 1.0
            )

          Vector3.norm(
            Vector3.subtract(List.last(tr.states).position_km, {-7000.0 * (1 + e), 0.0, 0.0})
          )
        end

      [coarse, fine] = errors
      assert_in_delta :math.log2(coarse / fine), 8.0, 0.65
    end
  end

  test "dense one-sided queries retain impulses at both coverage boundaries" do
    s = scenario(0.0, 60.0, 60.0)
    dv = {0.0, 0.01, 0.0}

    burns =
      for offset <- [0, 60] do
        ImpulsiveBurn.new!(
          "burn-#{offset}",
          Epoch.add(s.initial_state.epoch, offset),
          dv,
          s.initial_state.frame
        )
      end

    {:ok, trajectory} = propagate(%{s | maneuvers: burns}, retain_steps: 128)
    ephemeris = trajectory.assumptions.dense_ephemeris

    for burn <- burns do
      t = Epoch.to_seconds(burn.epoch)
      assert {:ok, left} = DenseEphemeris.at(ephemeris, t, :left)
      assert {:ok, right} = DenseEphemeris.at(ephemeris, t, :right)
      assert {:ok, ^right} = DenseEphemeris.at(ephemeris, t)
      assert right.position_km == left.position_km
      assert right.velocity_km_s == Vector3.add(left.velocity_km_s, dv)
    end
  end

  test "accepted mesh crosses outputs, and packed and sharded resumes match scalar after burns" do
    s = scenario(0.1, 12700.375, 113.0)

    burn =
      ImpulsiveBurn.new!(
        :trim,
        Epoch.add(s.initial_state.epoch, 1761.5),
        {0.0, 0.01, 0.0},
        s.initial_state.frame
      )

    s = %{s | maneuvers: [burn]}
    contact_offset = 2501.25
    epoch = Epoch.to_seconds(s.initial_state.epoch)
    opts = [initial_step_s: 200, contact_epochs_s: [epoch + contact_offset]]
    {:ok, tr} = propagate(s, opts)
    row = %{scenario: s, forces: [{Gravity, []}], integrator: {DOP853, opts}}
    desc = Numerical.descriptor(s)
    n = length(tr.states)

    run = fn i, k, opts ->
      Numerical.propagate_many(desc, [row], [s.initial_state], [{0, 0, i, k}], opts)
    end

    {:ok, [{:ok, full}]} = run.(0, n, [])
    assert full.states === tr.states
    {:ok, states, work} = Packed.encode(desc, [s.initial_state], [{0, 0, 0, n}])
    {:ok, result} = Packed.propagate_many(desc, [row], states, work)
    {:ok, expected, _} = Packed.encode(desc, tr.states, [])
    assert result.states === expected
    assert result.checkpoints === [full.checkpoint]

    final =
      Enum.reduce(Enum.with_index(full.states), nil, fn {expected, i}, prev ->
        opts = if prev, do: [checkpoints: %{0 => prev}], else: []
        {:ok, [{:ok, item}]} = run.(i, 1, opts)
        assert item.states === [expected]
        item.checkpoint
      end)

    assert final === full.checkpoint
    {:ok, retained} = propagate(s, [retain_steps: 1000] ++ opts)
    assert retained.states === tr.states
    ephem = retained.assumptions.dense_ephemeris
    assert Enum.any?(Tuple.to_list(ephem.segments), fn {_, stop, _} -> stop == contact_offset end)
    assert {:error, :invalid_integrator} = DOP853.prepare(contact_epochs_s: [epoch + 1, epoch])
    invalid = %{row | integrator: {DOP853, [retain_steps: 1000] ++ opts}}

    assert {:ok, [{:error, {:unsupported_output, :dense_ephemeris}, nil}]} =
             Numerical.propagate_many(desc, [invalid], [s.initial_state], [{0, 0, 0, n}])

    t = Epoch.to_seconds(burn.epoch)
    {:ok, before} = DenseEphemeris.at(ephem, t - 1.0e-6)
    {:ok, after_burn} = DenseEphemeris.at(ephem, t)

    assert_in_delta elem(after_burn.velocity_km_s, 1) - elem(before.velocity_km_s, 1),
                    0.01,
                    1.0e-8

    assert {:unknown, _} = DenseEphemeris.at(ephem, t + s.duration_s)
  end

  test "local tolerance refinement reduces one-day circular Kepler position error" do
    s = scenario(0.0, 86400.0, 86400.0)
    u = s.duration_s * :math.sqrt(s.central_body.mu_km3_s2 / 7000.0 ** 3)
    exact = {7000 * :math.cos(u), 7000 * :math.sin(u), 0.0}

    errors =
      for tol <- [1.0e-3, 1.0e-5, 1.0e-7] do
        {:ok, tr} =
          propagate(s,
            abs_position_km: tol,
            abs_velocity_km_s: tol / 1000,
            rel: tol / 7000,
            max_step_s: 1800
          )

        Vector3.norm(Vector3.subtract(List.last(tr.states).position_km, exact))
      end

    assert [coarse, mid, fine] = errors
    assert coarse > mid and mid > fine
    assert :math.log10(coarse / fine) / 4 > 0.8
  end

  test "nanosecond samples advance and minimum-step failures are typed" do
    s = scenario(0, 1.0e-9, 1.0e-9)

    assert {:ok, %{states: [a, b], assumptions: %{dense_ephemeris: dense}}} =
             propagate(s, retain_steps: 8)

    query = Epoch.add(a.epoch, 0, 500_000)
    assert {:ok, %{epoch: ^query}} = DenseEphemeris.at(dense, query)
    assert {:unknown, _} = DenseEphemeris.at(dense, Epoch.add(b.epoch, 0, 1))
    assert Epoch.diff_exact(b.epoch, a.epoch) == {0, 1_000_000}

    assert {:error, :step_size_underflow} =
             propagate(scenario(0.7, 1000, 1000),
               min_step_s: 500,
               max_step_s: 500,
               initial_step_s: 500,
               abs_position_km: 1.0e-14,
               abs_velocity_km_s: 1.0e-17
             )
  end

  test "attempt limits retain the last sample, and scalar retention enforces its own limit" do
    s = scenario(0, 65, 5)
    opts = [initial_step_s: 10, max_step_s: 10]
    row = %{scenario: s, forces: [{Gravity, []}], integrator: {DOP853, [max_steps: 1] ++ opts}}

    assert {:ok, [{:error, :max_steps_exceeded, cp}]} =
             Numerical.propagate_many(Numerical.descriptor(s), [row], [s.initial_state], [
               {0, 0, 0, 14}
             ])

    assert cp.cursor.index == 2
    assert {:error, :retained_step_limit} = propagate(s, [retain_steps: 1] ++ opts)
  end

  defmodule AlternativeStepper do
    @behaviour Numerical.Stepper
    @impl true
    defdelegate prepare(opts), to: DOP853
    @impl true
    defdelegate init(cursor, scenario), to: DOP853
    @impl true
    defdelegate sample(cursor, elapsed, rhs), to: DOP853
    @impl true
    defdelegate interpolate(segment, elapsed), to: DOP853
  end

  test "a dense stepper plugs in by callback and lands on a nearby hard stop" do
    s = scenario(0, 100.5, 5)

    {:ok, tr} =
      Numerical.propagate(
        s,
        [{Gravity, []}],
        {AlternativeStepper, [initial_step_s: 100, max_step_s: 100]}
      )

    assert tr.assumptions.controller.stats.accepted == 1
    assert tr.assumptions.controller.stats.max_h == 100.5
  end
end
