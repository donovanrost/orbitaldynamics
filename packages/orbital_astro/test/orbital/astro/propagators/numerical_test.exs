defmodule Orbital.Astro.Propagators.NumericalTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{ForceModels.AtmosphericDrag, ForceModels.Force, Scenario}
  alias Orbital.Astro.Propagators.{J2, Numerical, TwoBodyDrag}
  alias Numerical.{Gravity, Packed, RK4}

  alias Orbital.Foundation.{
    CentralBody,
    Epoch,
    Frame,
    StateVector,
    Spacecraft,
    Maneuver.ImpulsiveBurn
  }

  defmodule Constant do
    @behaviour Force
    @impl true
    def prepare(value, _context), do: {:ok, value}
    @impl true
    def acceleration(value, _, _, _, nil), do: {value, 0.0, 0.0}
    @impl true
    def describe(value), do: %{constant: value}
  end

  defmodule Timed do
    @behaviour Force
    @impl true
    def prepare(cutoff, _), do: {:ok, cutoff}
    @impl true
    def acceleration(cutoff, t, _, _, nil) when t <= cutoff, do: {t, 0.0, 0.0}
    def acceleration(_, _, _, _, nil), do: {:error, :expired_snapshot}
    @impl true
    def describe(cutoff), do: %{cutoff: cutoff}
  end

  defmodule StepAcceleration do
    @behaviour Force
    @impl true
    def prepare(t, _), do: {:ok, t}
    @impl true
    def describe(t), do: %{step_at: t}
    @impl true
    def acceleration(t, time, _, _, _), do: {if(time < t, do: 0.0, else: 1.0), 0.0, 0.0}
    @impl true
    def known_breaks(t), do: fn start, stop -> if t > start and t <= stop, do: t end
  end

  test "RK4 and dense DOP853 use one-sided derivatives at a known force change", %{s: template} do
    s = %{template | duration_s: 60.0, output_step_s: 10.0, maneuvers: []}
    epoch = Epoch.to_seconds(s.initial_state.epoch)

    for transition <- [20.0, 24.375], module <- [RK4, Numerical.DOP853] do
      assert {:ok, trajectory} =
               Numerical.propagate(
                 s,
                 [{StepAcceleration, epoch + transition}],
                 {module, [max_step_s: 40.0]}
               )

      for state <- trajectory.states do
        t = Epoch.to_seconds(state.epoch) - epoch
        coast = max(0.0, t - transition)

        x =
          elem(s.initial_state.position_km, 0) + elem(s.initial_state.velocity_km_s, 0) * t +
            0.5 * coast ** 2

        assert_in_delta elem(state.position_km, 0), x, 5.0e-10

        assert_in_delta elem(state.velocity_km_s, 0),
                        elem(s.initial_state.velocity_km_s, 0) + coast,
                        1.0e-11
      end
    end
  end

  defmodule LegacyIntegrator do
    defdelegate prepare(opts), to: RK4
    defdelegate advance(rhs, controller, y, dt), to: RK4
  end

  defmodule DensityOnly do
    alias Orbital.Astro.Environment.ExponentialAtmosphereProvider, as: Base
    defdelegate capabilities(), to: Base
    defdelegate fetch(kind, opts), to: Base
  end

  setup do
    body = CentralBody.earth()
    frame = Frame.earth_inertial_j2000()
    epoch = Epoch.new!(12345.125, :tdb)
    state = StateVector.new!({6778.0, 17.0, 0.25}, {0.1, 7.5, 0.25}, epoch, frame)
    craft = Spacecraft.new!(:demo, 100.0, area_m2: 4.0, drag_coefficient: 2.2)
    burn = ImpulsiveBurn.new!(:trim, Epoch.add(epoch, 17.125), {0.0, 0.001, 0.0}, frame)

    scenario =
      Scenario.new!(:orbit, craft, state,
        central_body: body,
        duration_s: 79.375,
        output_step_s: 17.125,
        maneuvers: [burn]
      )

    row = %{
      scenario: scenario,
      forces: [{Gravity, [degree: 2, order: 0]}],
      integrator: {RK4, [max_step_s: 10.0]}
    }

    %{s: scenario, state: state, desc: Numerical.descriptor(scenario), row: row}
  end

  test "scalar presets report overflow and their raising interfaces retain ArithmeticError", %{
    s: s,
    state: state
  } do
    tiny = %{s | initial_state: %{state | position_km: {1.0e-120, 0.0, 0.0}}}

    for preset <- [Orbital.Astro.Propagators.TwoBody, J2] do
      assert {:error, :numerical_overflow} = preset.propagate(tiny)

      assert_raise ArithmeticError, "bad argument in arithmetic expression", fn ->
        preset.propagate!(tiny)
      end
    end

    assert_raise ArithmeticError, fn -> J2.propagate_into(tiny, [], &Enum.to_list/1) end
  end

  test "contributions preserve configured sum order" do
    for {values, expected} <- [{[1.0e16, -1.0e16, 1.0], 1.0}, {[1.0e16, 1.0, -1.0e16], 0.0}] do
      {:ok, forces} = Force.prepare_all(Enum.map(values, &{Constant, &1}), %{})
      assert Force.compile(forces).(0, nil, nil) === {expected, 0.0, 0.0}
    end
  end

  test "RK stages receive the absolute epoch", %{s: s, state: state} do
    short = %{s | duration_s: 1.0, output_step_s: 1.0, maneuvers: []}
    {:ok, trajectory} = Numerical.propagate(short, [{Timed, 1.0e6}])
    [_, final] = trajectory.states
    {vx, _, _} = final.velocity_km_s

    assert_in_delta vx,
                    elem(state.velocity_km_s, 0) + Epoch.to_seconds(state.epoch) + 0.5,
                    1.0e-10
  end

  test "mixed term and wire work preserves duplicates and scalar results", %{
    s: s,
    state: state,
    desc: desc,
    row: row
  } do
    drag = %{row | forces: [{Gravity, []}, {AtmosphericDrag, []}]}
    {:ok, a} = J2.propagate(s, max_step_s: 10.0)
    {:ok, b} = TwoBodyDrag.propagate(s, max_step_s: 10.0)
    {:ok, rich} = Numerical.propagate(s, drag.forces, drag.integrator)
    assert rich.states === b.states
    work = [{0, 1, 0, 6}, {0, 0, 0, 6}, {0, 1, 0, 6}]

    assert {:ok, [{:ok, first}, {:ok, second}, {:ok, first}]} =
             Numerical.propagate_many(desc, [row, drag], [state], work)

    assert first.states === b.states
    assert second.states === a.states
    assert first.stm == nil
    {:ok, states, jobs} = Packed.encode(desc, [state], work)
    {:ok, wire} = Packed.propagate_many(desc, [row, drag], states, jobs)
    assert wire.status == <<1, 1, 1>>
    {:ok, expected, _} = Packed.encode(desc, b.states ++ a.states ++ b.states, [])
    assert wire.states == expected
    assert wire.checkpoints === [first.checkpoint, second.checkpoint, first.checkpoint]
  end

  test "prepared empirical drag is identical across packed rows and a weather-boundary continuation",
       %{s: template} do
    alias Orbital.Astro.ReferenceData
    alias ReferenceData.MsisWeather
    # Give each UTC day a distinct observed flux and keep the three-hour history available.
    [header, row | _] =
      File.read!("test/fixtures/reference_data/synthetic_sw.csv")
      |> String.split("\n", trim: true)

    lines =
      for i <- 0..6 do
        row
        |> String.split(",")
        |> List.replace_at(0, Date.to_iso8601(Date.add(~D[2020-01-01], i)))
        |> List.replace_at(24, to_string(100 + i))
        |> Enum.join(",")
      end

    {:ok, input} =
      ReferenceData.ingest(:celestrak_sw_csv, Enum.join([header | lines], "\n"),
        source: "synthetic"
      )

    {:ok, weather} = MsisWeather.prepare(input)
    epoch = Epoch.new!(Date.diff(~D[2020-01-05], ~D[2000-01-01]) * 86400 - 43200 - 17, :utc)
    state = %{template.initial_state | epoch: epoch}
    s = %{template | initial_state: state, maneuvers: [], duration_s: 60, output_step_s: 10}
    desc = Numerical.descriptor(s)
    frame = {:uniform_rotation, epoch, 0, 7.292115e-5}
    provider = {Orbital.Astro.Environment.NRLMSISE00, [weather: weather, body_frame: frame]}

    row = %{
      scenario: s,
      forces: [{Gravity, []}, {AtmosphericDrag, [atmosphere_provider: provider]}],
      integrator: {Numerical.DOP853, [max_step_s: 30]}
    }

    run = fn first, count, opts ->
      Numerical.propagate_many(desc, [row], [state], [{0, 0, first, count}], opts)
    end

    {:ok, [{:ok, full}]} = run.(0, 7, [])
    {:ok, [{:ok, left}]} = run.(0, 2, [])
    {:ok, [{:ok, right}]} = run.(2, 5, checkpoints: %{0 => left.checkpoint})
    assert left.states ++ right.states === full.states
    assert right.checkpoint === full.checkpoint
    {:ok, binary, jobs} = Packed.encode(desc, [state], [{0, 0, 0, 7}, {0, 0, 0, 7}])
    {:ok, wire} = Packed.propagate_many(desc, [row], binary, jobs)
    {:ok, expected, _} = Packed.encode(desc, full.states ++ full.states, [])
    assert wire.states === expected
  end

  test "continuation at a fractional output after a burn preserves states and adaptive statistics",
       %{state: state, row: row, desc: desc} do
    for mode <- [:fixed_step, :adaptive_step] do
      config = %{row | integrator: {RK4, [integration: mode, max_step_s: 10.0]}}

      run = fn first, count, opts ->
        Numerical.propagate_many(desc, [config], [state], [{0, 0, first, count}], opts)
      end

      {:ok, [{:ok, full}]} = run.(0, 6, [])
      {:ok, [{:ok, left}]} = run.(0, 2, [])
      {:ok, [{:ok, right}]} = run.(2, 4, checkpoints: %{0 => left.checkpoint})
      assert left.states ++ right.states === full.states
      assert full.checkpoint === right.checkpoint

      assert {:ok, [{:error, :checkpoint_mismatch, nil}]} =
               run.(3, 1, checkpoints: %{0 => left.checkpoint})

      other = %{config | forces: [{Gravity, []}]}

      assert {:ok, [{:error, :checkpoint_mismatch, nil}]} =
               Numerical.propagate_many(desc, [other], [state], [{0, 0, 2, 1}],
                 checkpoints: %{0 => left.checkpoint}
               )
    end
  end

  test "typed domain failures retain a cursor and leave other items valid", %{
    desc: desc,
    row: row,
    state: state
  } do
    expiring = %{row | forces: [{Timed, Epoch.to_seconds(state.epoch) + 18.0}]}
    work = [{0, 1, 0, 4}, {0, 0, 0, 2}]

    {:ok, [{:error, :expired_snapshot, checkpoint}, {:ok, _}]} =
      Numerical.propagate_many(desc, [row, expiring], [state], work)

    assert checkpoint.cursor.index == 1
    {:ok, states, jobs} = Packed.encode(desc, [state], work)
    {:ok, wire} = Packed.propagate_many(desc, [row, expiring], states, jobs)
    assert wire.status == <<0, 1>>
    assert wire.reasons == %{0 => :expired_snapshot}
    assert byte_size(wire.states) == 6 * 64
  end

  test "an incoming orbit below the atmosphere domain fails independently", %{
    state: state,
    row: row,
    desc: desc
  } do
    drag = %{row | forces: [{Gravity, []}, {AtmosphericDrag, []}]}
    low = %{state | position_km: {6300.0, 0.0, 0.0}}
    work = [{1, 0, 0, 2}, {0, 0, 0, 2}]

    assert {:ok, [{:error, {:invalid_state, :altitude_km}, last}, {:ok, _}]} =
             Numerical.propagate_many(desc, [drag], [state, low], work)

    assert last.cursor.index == 0
  end

  test "augmented samples, shards and wire rows agree through an impulse", ctx do
    opts = [outputs: [:state, :stm]]
    selectors = [{:force, 1, :drag_coefficient}]
    forces = [{Gravity, [degree: 2]}, {AtmosphericDrag, []}]

    for integrator <- [
          {RK4, [max_step_s: 5]},
          {RK4, [integration: :adaptive_step]},
          {Numerical.DOP853, []}
        ] do
      row = Map.merge(ctx.row, %{integrator: integrator, forces: forces, parameters: selectors})

      {:ok, result} =
        Numerical.propagate_variational(ctx.s, forces, integrator, parameters: selectors)

      {:ok, plain} = Numerical.propagate(ctx.s, forces, integrator)
      assert result.trajectory.states === plain.states
      assert result.trajectory.assumptions.controller === plain.assumptions.controller
      assert length(result.stm) == 6
      assert length(hd(result.stm)) == 42

      run = fn first, count, extra ->
        Numerical.propagate_many(
          ctx.desc,
          [row],
          [ctx.state],
          [{0, 0, first, count}],
          opts ++ extra
        )
      end

      {:ok, [{:ok, left}]} = run.(0, 2, [])
      {:ok, [{:ok, right}]} = run.(2, 4, checkpoints: %{0 => left.checkpoint})
      assert left.stm ++ right.stm === result.stm
      bad = %{row | parameters: [{:force, 0, :missing}]}
      {:ok, states, jobs} = Packed.encode(ctx.desc, [ctx.state], [{0, 0, 0, 6}, {0, 1, 0, 2}])
      {:ok, packed} = Packed.propagate_many(ctx.desc, [row, bad], states, jobs, opts)
      assert packed.status == <<1, 0>>

      assert packed.stm.data ==
               for(matrix <- result.stm, row <- matrix, into: <<>>, do: <<row::float-64>>) <>
                 :binary.copy(<<0>>, 2 * 42 * 8)
    end
  end

  test "dense variational samples cover initial, interior, impulse and final epochs", ctx do
    for duration <- [0.0, ctx.s.duration_s] do
      s = if duration == 0, do: %{ctx.s | duration_s: duration, maneuvers: []}, else: ctx.s

      {:ok, result} =
        Numerical.propagate_variational(
          s,
          ctx.row.forces,
          {Numerical.DOP853, [retain_steps: 300]},
          []
        )

      eph = result.trajectory.assumptions.dense_ephemeris

      for {state, matrix} <- Enum.zip(result.trajectory.states, result.stm) do
        t = Epoch.to_seconds(state.epoch)
        assert {:ok, ^state} = Numerical.DenseEphemeris.at(eph, t)
        assert {:ok, ^matrix} = Numerical.DenseEphemeris.stm_at(eph, t)
        assert {:ok, {^state, ^matrix}} = Numerical.DenseEphemeris.state_and_stm_at(eph, t)
      end

      for limits <- [:jumps, :switch_limits], {t, _} <- eph.jumps, side <- [:left, :right] do
        e = %{eph | jumps: %{}, switch_limits: %{}} |> Map.put(limits, eph.jumps)
        epoch = eph.origin + t
        assert {:ok, st} = Numerical.DenseEphemeris.at(e, epoch, side)
        assert {:ok, flat} = Numerical.DenseEphemeris.stm_at(e, epoch, side)
        assert {:ok, {^st, ^flat}} = Numerical.DenseEphemeris.state_and_stm_at(e, epoch, side)
      end

      if duration > 0 do
        {:ok, matrix} =
          Numerical.DenseEphemeris.stm_at(eph, Epoch.to_seconds(ctx.state.epoch) + 2.25)

        assert_in_delta Enum.at(matrix, 3), 2.25, 1.0e-4
      end
    end
  end

  test "central differences require opt-in and cannot supply unknown parameters", ctx do
    forces = [{Constant, 1.0}]

    assert {:error, {:unsupported_output, {:stm, Constant}}} =
             Numerical.propagate_variational(ctx.s, forces, ctx.row.integrator, [])

    {:ok, result} =
      Numerical.propagate_variational(ctx.s, forces, ctx.row.integrator,
        partials: :central_difference
      )

    assert_in_delta Enum.at(List.last(result.stm), 3), ctx.s.duration_s, 1.0e-12

    assert {:error, {:unsupported_parameter, Constant}} =
             Numerical.propagate_variational(ctx.s, forces, ctx.row.integrator,
               partials: :central_difference,
               parameters: [{:force, 0, :unknown}]
             )
  end

  test "STM support, provider slope and dimensions are checked before stepping", ctx do
    assert {:error, {:unsupported_output, {:stm, LegacyIntegrator}}} =
             Numerical.propagate_variational(ctx.s, ctx.row.forces, {LegacyIntegrator, []}, [])

    drag = [{AtmosphericDrag, [atmosphere_provider: DensityOnly]}]

    assert {:error, {:missing_density_slope, DensityOnly}} =
             Numerical.propagate_variational(ctx.s, drag, ctx.row.integrator, [])

    assert {:ok, result} =
             Numerical.propagate_variational(ctx.s, drag, ctx.row.integrator,
               partials: :central_difference
             )

    assert [%{density_slope: :central_difference}] = result.trajectory.assumptions.partials

    run = fn params, count ->
      Numerical.propagate_many(
        ctx.desc,
        [Map.put(ctx.row, :parameters, params)],
        [ctx.state],
        [{0, 0, 0, count}],
        outputs: [:state, :stm]
      )
    end

    assert {:error, :invalid_parameter_layout} = run.([:bad], 1)
    assert {:error, :invalid_parameter_layout} = run.(List.duplicate({:force, 0, :cd}, 17), 1)
    assert {:error, :batch_limit} = run.([{:force, 0, :unavailable}], 65536)
  end

  test "fixed inertial velocity reset composes the two coast matrices", ctx do
    burn = ctx.s.output_step_s
    {:ok, full} = Numerical.propagate_variational(ctx.s, ctx.row.forces, ctx.row.integrator, [])
    post = Enum.at(full.trajectory.states, 1)
    coast = %{ctx.s | initial_state: post, maneuvers: [], duration_s: ctx.s.duration_s - burn}
    {:ok, right} = Numerical.propagate_variational(coast, ctx.row.forces, ctx.row.integrator, [])
    a = Enum.at(full.stm, 1)
    b = List.last(right.stm)
    result = List.last(full.stm)

    for i <- 0..5, j <- 0..5 do
      composed = Enum.sum(for k <- 0..5, do: Enum.at(b, 6 * i + k) * Enum.at(a, 6 * k + j))
      assert_in_delta composed, Enum.at(result, 6 * i + j), 1.0e-12
    end
  end

  test "wire shape, descriptor, request indices and output budgets are checked", %{
    desc: desc,
    row: row,
    state: state
  } do
    assert {:error, :invalid_descriptor} =
             Numerical.propagate_many(%{desc | version: 1}, [], [], [])

    assert {:error, :invalid_table} = Packed.propagate_many(desc, [row], <<0>>, <<>>)

    assert {:error, :invalid_state_encoding} =
             Packed.propagate_many(desc, [row], <<0::128, 0x7FF8000000000000::64, 0::320>>, <<>>)

    assert {:error, :invalid_work} =
             Numerical.propagate_many(desc, [row], [state], [{1, 0, 0, 1}])

    assert {:error, :batch_limit} =
             Numerical.propagate_many(desc, [row], [state], [{0, 0, 0, 65537}])

    assert {:ok, []} =
             Numerical.propagate_many(desc, [], [], [], outputs: [:state, :stm])

    wrong = %{state | frame: Frame.earth_fixed()}

    assert {:ok, [{:error, :state_descriptor_mismatch, nil}]} =
             Numerical.propagate_many(desc, [row], [wrong], [{0, 0, 0, 1}])
  end
end
