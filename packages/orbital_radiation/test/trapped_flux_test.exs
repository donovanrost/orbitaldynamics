defmodule Orbital.Radiation.TrappedFluxTest do
  use ExUnit.Case, async: true
  alias Orbital.Radiation.{Orbit, Synthetic, TrappedFlux, Spectrum, Regions}
  alias Orbital.Events.EventSearch.{Function, Source}
  alias Orbital.Foundation.{Epoch, Trajectory}

  test "GCRF samples are independent of chunk boundaries and single-point refinement" do
    alias Orbital.Astro.EarthOrientation.Timeline
    source = Orbit.source(:leo, 4, Orbital.Foundation.Frame.gcrf())
    {:ok, tl} = Timeline.prepare(:nominal, source.start, source.stop)

    states =
      for i <- 0..4100 do
        {:ok, state} = Source.at(source, i * 60.0)
        state
      end

    expected = TrappedFlux.positions!(states, tl)

    for n <- [17, 4096] do
      assert expected ==
               Enum.flat_map(Enum.chunk_every(states, n), &TrappedFlux.positions!(&1, :nominal))
    end

    assert [List.last(expected)] == TrappedFlux.positions!([List.last(states)], :nominal)
    model = Synthetic.prepare()

    assert TrappedFlux.sample(model, source, [1], step_s: 60, earth_orientation: tl) ==
             TrappedFlux.sample(model, source, [1], step_s: 60, earth_orientation: :nominal)
  end

  test "map pin and field pin are mandatory" do
    assert_raise ArgumentError, ~r/SHA-256/, fn -> TrappedFlux.prepare!(:ap8min, "", "") end
  end

  test "interpolation in scaled B, L and energy and one-sided energy edges" do
    m = Synthetic.prepare()

    s =
      TrappedFlux.lookup(m, [{1.2, 1}, {1.2, 0.9}, {1.1, 1}, {1.2, 1.10105}, {1.2, 5}, {4, 1}], [
        1,
        5.5,
        10,
        20,
        25,
        30
      ])

    assert Spectrum.cell(s, 0, 0).integral == 100_000
    assert Spectrum.cell(s, 0, 0).clipped and Spectrum.cell(s, 0, 5).clipped
    assert Spectrum.cell(s, 0, 1) == Spectrum.cell(s, 1, 1)
    assert_in_delta Spectrum.cell(s, 0, 1).integral, 10 ** 4.5, 1.0e-8
    assert_in_delta Spectrum.cell(s, 0, 1).differential, 10 ** 4.5 * :math.log(10) / 9, 0.001
    assert_in_delta Spectrum.cell(s, 2, 2).integral, 10 ** 2.5, 1.0e-8
    assert_in_delta Spectrum.cell(s, 3, 2).integral, 10 ** 3.7475, 1.0e-8
    assert Spectrum.cell(s, 4, 2).integral_status == :below_map
    assert Spectrum.cell(s, 4, 2).differential_status == :below_map
    assert Spectrum.cell(s, 5, 2).integral_status == :outside_l_range
    assert Spectrum.cell(s, 0, 4).nonmonotonic
    assert_raise ArgumentError, fn -> TrappedFlux.lookup(m, [{1, 1}], [31]) end
    assert_raise ArgumentError, fn -> TrappedFlux.lookup(m, [{1, 1}], [10, 1]) end
  end

  test "missing secants, trace failures and trapezoid-weighted coverage" do
    m = Synthetic.prepare()
    s = TrappedFlux.lookup(m, [{1.2, 1}, {1.2, 1.5}, {4, 1}], [10, 20])
    assert Spectrum.cell(s, 1, 0).integral_status == :valid
    assert Spectrum.cell(s, 1, 1).differential_status == :below_map
    # A valid integral just below the missing plane has no upper secant.
    edge = TrappedFlux.lookup(m, [{1.2, 1.5}], [19.9995])
    assert Spectrum.cell(edge, 0, 0).integral_status == :valid
    assert Spectrum.cell(edge, 0, 0).differential_status == :missing_endpoint
    s = %{s | epochs: Enum.map([0, 2, 8], &Epoch.new!(&1, :tai))}
    [a, b] = Spectrum.fluence(s).bins
    assert a.integral_seconds == %{valid: 5.0, outside_l_range: 3.0}
    assert b.differential_seconds == %{valid: 1.0, below_map: 4.0, outside_l_range: 3.0}
    assert_in_delta a.integral_fluence, 10000 + 4 * Spectrum.cell(s, 1, 0).integral, 1.0e-6
    assert a.mean_integral == a.integral_fluence / 8
    assert Spectrum.spatial_status(TrappedFlux.flux(m, [{1000, 0, 0}], [10]), 0) == :trace_failed
  end

  test "an undefined position does not poison neighboring traces" do
    m = Synthetic.prepare()
    s = TrappedFlux.flux(m, [{7000, 0, 0}, {0, 0, 0}, {7000, 0, 0}], [10])
    assert Spectrum.coordinates(s, 0) == Spectrum.coordinates(s, 2)
    assert Spectrum.coordinates(s, 0).b_nt > 0
    assert Spectrum.coordinates(s, 1).vector_nt == {0.0, 0.0, 0.0}
    assert Spectrum.cell(s, 1, 0).differential_status == :trace_failed
  end

  test "ordered chunk evaluation matches a single batch across the split" do
    source = Orbit.source(:leo)
    m = Synthetic.prepare()
    s = TrappedFlux.sample(m, source, [1, 10], step_s: 20)
    points = for t <- 0..86400//20, do: elem(Source.at(source, t), 1).position_km
    assert %{s | epochs: nil} == TrappedFlux.flux(m, points, [1, 10])
    assert Enum.map(s.epochs, &Epoch.to_seconds/1) == Enum.to_list(0..86400//20)
  end

  test "trajectory anchors and bounded resampling include final short step" do
    s = Orbit.source(:leo)
    states = for t <- [0, 7, 15], do: elem(Source.at(s, t), 1)
    traj = %Trajectory{states: states, scenario_id: :leo, assumptions: %{}}
    m = Synthetic.prepare()
    assert Spectrum.size(TrappedFlux.sample(m, traj, [10])) == 3

    assert Enum.map(TrappedFlux.sample(m, traj, [10], step_s: 6).epochs, &Epoch.to_seconds/1) == [
             0,
             6,
             12,
             15
           ]
  end

  test "a gap clips active windows without fabricating crossings" do
    s = Orbit.source(:leo)

    f =
      Function.new!(
        "test.flux",
        fn state ->
          if Epoch.to_seconds(state.epoch) == 10, do: {:unknown, :gap}, else: {:ok, 4, nil, %{}}
        end,
        units: "x",
        value_tolerance: 0
      )

    {:ok, result} =
      Regions.crossings(
        s,
        f,
        3,
        Keyword.put(Orbit.controls(s, 2), :ends_at, Epoch.new!(20, :tai))
      )

    assert [%{entry: :clipped, exit: :unknown}, %{entry: :unknown, exit: :clipped}] =
             result.windows

    assert result.uncovered_intervals != []
  end

  test "environment thresholds preserve batch values, units, sign and provenance" do
    alias Orbital.Events.EventDetectors.Thresholds
    m = Synthetic.prepare()
    s = Orbit.source(:leo)
    states = for t <- [0, 5100, 6000], do: elem(Source.at(s, t), 1)

    for kind <- [:integral, :differential, :b_nt, :l] do
      q = Regions.quantity(m, kind, energy_mev: 10)
      f = Thresholds.environment("region", q, 10, condition: :nonpositive)
      assert f.units == q.units and f.assumptions["model"] == "synthetic"
      {:ok, results} = f.scan_batch.(states)
      assert results == Enum.map(states, &Function.call(f, &1))
      assert f.condition == :nonpositive

      for {state, {:ok, v, _, _}} <- Enum.zip(states, results) do
        {:ok, raw, _, _} = Function.call(q, state)
        assert v == raw - 10
      end
    end
  end

  test "the clipped endpoint can be the maximum" do
    s = Orbit.source(:leo)

    q =
      Function.new!("rising", fn state -> {:ok, Epoch.to_seconds(state.epoch), nil, %{}} end,
        units: "x",
        value_tolerance: 0
      )

    {:ok, %{windows: [w]}} =
      Regions.crossings(
        s,
        q,
        3,
        Keyword.put(Orbit.controls(s, 2), :ends_at, Epoch.new!(20, :tai))
      )

    assert w.exit == :clipped and w.peak.value == 20 and w.peak.epoch_s == 20
    assert w.entry["timing_target"] == "threshold_transition"
  end

  @tag timeout: 120_000
  test "synthetic South Atlantic crossings on a 28.5 degree LEO day against a one-second scan" do
    s = Orbit.source(:leo)
    m = Synthetic.prepare()
    q = Regions.quantity(m, :integral, energy_mev: 10)
    threshold = 4265
    {:ok, result} = Regions.crossings(s, q, threshold, Orbit.controls(s))
    spectrum = TrappedFlux.sample(m, s, [10], step_s: 1)
    flags = for <<v::little-float <- spectrum.integral>>, do: v >= threshold

    edges =
      for {[a, b], t} <- Enum.with_index(Enum.chunk_every(flags, 2, 1, :discard), 1),
          a != b,
          do: t

    assert length(edges) == 10
    assert length(result.windows) == 5

    for {w, [a, b]} <- Enum.zip(result.windows, Enum.chunk_every(edges, 2)) do
      assert_in_delta w.starts_at_s, a, 2
      assert_in_delta w.ends_at_s, b, 2
      assert w.peak.epoch_s >= w.starts_at_s and w.peak.epoch_s <= w.ends_at_s
      assert w.peak.value >= threshold
      assert (b - a) in 100..600
      {:ok, state} = Source.at(s, (a + b) / 2)
      {x, y, z} = state.position_km
      assert x > 0 and y < 0
      assert z < 0
    end
  end
end
