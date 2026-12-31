defmodule Orbital.Astro.Propagators.NativeArcTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Numerical.{DOP853, DenseEphemeris, Gravity, RK4, StateArc}
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}
  alias Orbital.Foundation.Maneuver.ImpulsiveBurn

  @forces [{Gravity, []}]
  defp scenario do
    state =
      StateVector.new!(
        {7000.0, 0.0, -0.0},
        {0.0, 4.7, 5.9},
        Epoch.new!(850_000_000, 123_456_789_123_456, :tdb),
        Frame.earth_inertial_j2000()
      )

    Scenario.new!(:coast, Spacecraft.new!(:sat, 1.0), state,
      duration_s: 7200.25,
      output_step_s: 60
    )
  end

  defp pack(rows) do
    for {a, b, {r, v}} <- Tuple.to_list(rows), into: <<>> do
      data =
        for poly <- [r, v],
            {x, y, z} <- Tuple.to_list(poly),
            into: <<>>,
            do: <<x::little-float, y::little-float, z::little-float>>

      <<a::little-float, b::little-float, data::binary>>
    end
  end

  defp bits(value), do: :erlang.term_to_binary(value, [:deterministic])

  test "dense coefficients, left knots, split epochs and last emitted coverage match scalar" do
    s = scenario()
    t = Epoch.to_seconds(s.initial_state.epoch)

    for degree <- [0, 2], times <- [:uniform, [0, 0, 1.0e-9, 2.0e-9, 11, 11.0, 2777.125]] do
      f = [{Gravity, [degree: degree]}]

      int =
        {DOP853,
         [
           initial_step_s: 600,
           max_step_s: 600,
           retain_steps: 2048,
           contact_epochs_s: [t + 651, t + 1511]
         ]}

      {:ok, ref} = Numerical.reference(s, f, int, times)

      {:ok, tr} =
        if times == :uniform,
          do: Numerical.propagate(s, f, int),
          else: Numerical.propagate_at(s, f, int, times)

      a = ref.assumptions.dense_ephemeris
      b = tr.assumptions.dense_ephemeris
      assert DenseEphemeris.step_count(a) == DenseEphemeris.step_count(b)
      assert bits(tr) == bits(update_in(ref.assumptions.dense_ephemeris.segments, &pack/1))
      assert tr.assumptions.controller.stats.rejected > 0

      for {start, stop, _} <- Tuple.to_list(a.segments),
          offset <- [start, (start + stop) / 2, stop],
          time <- [Epoch.add(a.reference_epoch, offset), t + offset],
          side <- [:left, :right] do
        assert bits(DenseEphemeris.at(a, time, side)) == bits(DenseEphemeris.at(b, time, side))
      end

      assert DenseEphemeris.at(b, b.final.epoch) == {:ok, b.final}
      assert {:unknown, _} = DenseEphemeris.at(b, Epoch.add(b.final.epoch, 0, 1))
      assert {:unknown, _} = DenseEphemeris.at(b, Epoch.add(b.reference_epoch, 0, -1))
      assert {:error, :invalid_dense_history} = DenseEphemeris.at(%{b | segments: <<1>>}, t + 1)
    end
  end

  test "the winning bound retains its exact numeric type, including ties and hard landings" do
    s = scenario()

    for {opts, expected} <- [
          {[initial_step_s: 60, min_step_s: 60.0], 60.0},
          {[initial_step_s: 60.0, min_step_s: 60], 60},
          {[initial_step_s: 60.0, max_step_s: 60], 60},
          {[initial_step_s: 60, max_step_s: 60.0], 60.0},
          {[initial_step_s: 60, min_step_s: 60, max_step_s: 60.0], 60.0},
          {[min_step_s: 60, max_step_s: 60.0], 60},
          {[min_step_s: 60.0, max_step_s: 60], 60.0},
          {[initial_step_s: 60], 60}
        ] do
      for {duration, extremum} <- [{60, 60.0}, {120, expected}] do
        arc = %{s | duration_s: duration}
        int = {DOP853, opts}
        assert {:ok, tr} = Numerical.propagate(arc, @forces, int)
        assert tr.assumptions.controller.stats.min_h === extremum
        assert tr.assumptions.controller.stats.max_h === extremum
        assert {:ok, ^tr} = Numerical.reference(arc, @forces, int, :uniform)
      end
    end
  end

  test "projected hard stops can coincide without consuming an extra attempt" do
    s = scenario()
    s = %{s | initial_state: %{s.initial_state | epoch: Epoch.new!(-1000, :tdb)}}
    opts = [contact_epochs_s: [0.0, 1.0e-15], max_step_s: 120]
    assert {:ok, tr} = Numerical.propagate(s, @forces, {DOP853, opts})
    assert {:ok, ^tr} = Numerical.reference(s, @forces, {DOP853, opts}, :uniform)

    assert {:ok, other} =
             Numerical.propagate(
               s,
               @forces,
               {DOP853, Keyword.put(opts, :contact_epochs_s, [0.0])}
             )

    assert tr.states === other.states
    assert tr.assumptions.controller.stats === other.assumptions.controller.stats
  end

  test "J2 agrees with independent small fixed RK4 steps" do
    s = scenario()
    f = [{Gravity, [degree: 2]}]

    {:ok, a} =
      Numerical.propagate_at(
        s,
        f,
        {DOP853, [abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13, rel: 1.0e-14]},
        [3600]
      )

    {:ok, b} = Numerical.propagate_at(s, f, {RK4, [max_step_s: 1.0]}, [3600])
    x = hd(a.states)
    y = hd(b.states)
    assert Vector3.norm(Vector3.subtract(x.position_km, y.position_km)) < 1.0e-6
    assert Vector3.norm(Vector3.subtract(x.velocity_km_s, y.velocity_km_s)) < 1.0e-9
  end

  defmodule Custom do
    def prepare(cfg, _), do: {:ok, cfg}
    def describe(_), do: %{model: :gravity}
    def known_breaks(_), do: fn t, _ -> t + 100 end
    def acceleration(_, _, _, _, _), do: {:error, :custom_failure}
  end

  test "one native call per eligible arc, never before validation or for unsupported dynamics" do
    s = scenario()
    y = s.initial_state
    int = {DOP853, []}
    burn = ImpulsiveBurn.new!(:trim, Epoch.add(y.epoch, 45), {0.0, 0.01, 0.0}, y.frame)
    Code.ensure_loaded!(StateArc)
    mfa = {StateArc, :run, 3}
    :erlang.trace_pattern(mfa, true, [:call_count])

    try do
      assert {:ok, _} = Numerical.propagate(s, @forces, int)
      assert {:ok, _} = Numerical.propagate_at(s, @forces, int, [120, 120])

      assert {:error, :max_steps_exceeded} =
               Numerical.propagate(s, @forces, {DOP853, [max_steps: 1]})

      assert {:call_count, 3} = :erlang.trace_info(mfa, :call_count)
      assert {:error, :invalid_sample_offsets} = Numerical.propagate_at(s, [], int, [1, 0])
      assert {:error, :invalid_force_list} = Numerical.propagate(s, [], int)
      assert {:error, :custom_failure} = Numerical.propagate(s, [{Custom, []}], int)
      assert {:ok, _} = Numerical.propagate_at(s, @forces ++ @forces, int, [1])
      assert {:ok, _} = Numerical.propagate_at(%{s | maneuvers: [burn]}, @forces, int, [60])
      assert {:ok, _} = Numerical.propagate_at(s, @forces, {RK4, []}, [1])
      assert {:ok, _} = Numerical.propagate_at(s, @forces, int, [0, 0])

      assert {:ok, _} =
               Numerical.propagate_at(
                 %{s | initial_state: %{y | position_km: {7000, 0, 0}}},
                 @forces,
                 int,
                 [60]
               )

      assert {:ok, _} = Numerical.propagate_variational_at(s, @forces, int, [60])
      row = %{scenario: s, forces: @forces, integrator: int}

      assert {:ok, [{:ok, _}]} =
               Numerical.propagate_many(Numerical.descriptor(s), [row], [y], [{0, 0, 0, 2}])

      assert {:error, :max_steps_exceeded} =
               Numerical.propagate(
                 %{s | duration_s: 65536, output_step_s: 1},
                 @forces,
                 {DOP853, [max_steps: 1]}
               )

      assert {:call_count, 4} = :erlang.trace_info(mfa, :call_count)
    after
      :erlang.trace_pattern(mfa, false, [:call_count])
    end
  end

  test "overflow and force failure preserve their order even at an interior stage" do
    s = scenario()

    for {r, v, h, reason} <- [
          {0.05260015195876773, -1.0, 1.0, {:invalid_state, :position_km}},
          {1.0e120, 0.0, 1.0, :numerical_overflow},
          {7000.0, 1.0e308, 100.0, :numerical_overflow},
          {1.0e-190, 1.0e308, 100.0, {:invalid_state, :position_km}}
        ] do
      arc = %{
        s
        | initial_state: %{
            s.initial_state
            | position_km: {r, 0.0, 0.0},
              velocity_km_s: {v, 0.0, 0.0}
          }
      }

      int = {DOP853, [initial_step_s: h]}
      assert {:error, ^reason} = Numerical.reference(arc, @forces, int, :uniform)
      assert {:error, ^reason} = Numerical.propagate(arc, @forces, int)
    end
  end
end
