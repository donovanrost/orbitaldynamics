defmodule Orbital.Astro.Propagators.EnvironmentalArcTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Numerical.{DOP853, DenseEphemeris, Gravity, Native, NativeForces, StateArc}
  alias Orbital.Astro.Environment.{AnalyticMoon, AnalyticSun, Ephemeris, StagePositions}
  alias Orbital.Astro.ForceModels.{AtmosphericDrag, Force, ThirdBody}
  alias Orbital.Astro.ForceModels.SolarRadiationPressure, as: SRP
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Maneuver.ImpulsiveBurn}

  @opts [max_step_s: 60, retain_steps: 4096]
  defp fixture(t) do
    epoch = Epoch.new!(t, :tdb)

    y =
      StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.55, 0.0}, epoch, Frame.earth_inertial_j2000())

    craft =
      Spacecraft.new!(:probe, 250.0,
        area_m2: 2.0,
        drag_coefficient: 2.2,
        solar_radiation_pressure_area_m2: 2.0,
        solar_radiation_pressure_coefficient: 1.3
      )

    scene = Scenario.new!(:probe, craft, y, duration_s: 6000, output_step_s: 60)
    span = {epoch, Epoch.add(epoch, 6000)}
    gm = Orbital.Astro.Trajectory.Numerical.third_body_gm()

    bodies =
      for {key, mod} <- [sun: AnalyticSun, moon: AnalyticMoon] do
        {:ok, h} =
          if t == 0 do
            mod.prepare(span, outputs: :position)
          else
            {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
            Ephemeris.prepare(k, key, :earth, span, axes: :eci_j2000, outputs: :position)
          end

        {h, gm[key], "gm_de440.tpc"}
      end

    {scene,
     [
       {Gravity, [degree: 0]},
       {AtmosphericDrag, []},
       {ThirdBody, bodies},
       {SRP, [sun: elem(hd(bodies), 0)]}
     ]}
  end

  defp bits(x), do: :erlang.term_to_binary(x, [:deterministic])

  defp traced(expected, call) do
    mfas =
      [{Native, :propagate, 6}, {StateArc, :scalar, 4}, {Ephemeris, :position, 2}] ++
        for m <- [Gravity, AtmosphericDrag, ThirdBody, SRP], do: {m, :acceleration, 5}

    for {m, _, _} = mfa <- mfas do
      Code.ensure_loaded!(m)
      1 = :erlang.trace_pattern(mfa, true, [:call_count])
    end

    try do
      result = call.()

      [runs, scalar | callbacks] =
        Enum.map(mfas, fn mfa ->
          {:call_count, n} = :erlang.trace_info(mfa, :call_count)
          n
        end)

      assert {runs, scalar} == expected
      if runs == 1 and scalar == 0, do: assert(Enum.sum(callbacks) == 0)
      result
    after
      for mfa <- mfas, do: :erlang.trace_pattern(mfa, false, [:call_count])
    end
  end

  defp match_arc(s, f, o, times \\ :uniform) do
    int = {DOP853, o}
    ref = Numerical.reference(s, f, int, times)

    result =
      traced({1, 0}, fn ->
        if times == :uniform,
          do: Numerical.propagate(s, f, int),
          else: Numerical.propagate_at(s, f, int, times)
      end)

    case ref do
      {:ok, %{assumptions: %{dense_ephemeris: a}} = tr} ->
        {:ok, actual} = result
        b = actual.assumptions.dense_ephemeris
        assert is_binary(b.segments)
        assert DenseEphemeris.step_count(a) == DenseEphemeris.step_count(b)

        for {lo, hi, _} <- Tuple.to_list(a.segments), t <- [lo, (lo + hi) / 2, hi] do
          assert bits(DenseEphemeris.at(a, a.origin + t)) ==
                   bits(DenseEphemeris.at(b, b.origin + t))
        end

        assert bits(put_in(tr.assumptions.dense_ephemeris.segments, b.segments)) == bits(actual)

      _ ->
        assert bits(ref) == bits(result)
    end

    result
  end

  test "one transfer preserves both reference arcs, reordered forces and partial grids" do
    for t <- [0, 820_497_600] do
      {s, [g, d, b, p] = full} = fixture(t)
      {:ok, tr} = match_arc(s, full, @opts)

      assert %{accepted: 107, rejected: 0, initial_rhs: 2, stage_rhs: 1332, dense_rhs: 348} =
               tr.assumptions.controller.stats

      for forces <- [[g, d], [g, b], [g, p], [d, b, p, g], [d], [p], [b], [b, b], [p, b], [g, g]] do
        {:ok, _} = match_arc(s, forces, @opts, [0, 0.5, 0.5, 1299.25])
        {:ok, prepared} = Force.prepare_all(forces, s, :acceleration)
        {_, setup} = StagePositions.plan(prepared)
        {:ok, controller} = DOP853.prepare(@opts)
        y = s.initial_state

        assert {:ok, _, shared} =
                 Native.propagate(
                   {y.position_km, y.velocity_km_s},
                   {t, 6000},
                   NativeForces.encode(prepared),
                   controller.settings,
                   [],
                   [1.0]
                 )

        assert shared == is_function(setup)
      end

      {:ok, _} = match_arc(s, full, locate_contacts: false)
      {:ok, _} = match_arc(s, full, [contact_epochs_s: [t + 41.75, t + 611.0]] ++ @opts)
    end
  end

  test "rejection and real integration failures are never replayed" do
    {s, full} = fixture(0)
    {:ok, tr} = match_arc(s, full, initial_step_s: 1200.0, max_step_s: 1200.0)
    assert tr.assumptions.controller.stats.rejected > 0
    fall = %{s | initial_state: %{s.initial_state | velocity_km_s: {-1.0, 3.0, 0.0}}}
    assert {:ok, _} = match_arc(fall, full, @opts, [120])
    assert {:error, {:invalid_state, :altitude_km}} = match_arc(fall, full, @opts)
    assert {:error, :max_steps_exceeded} = match_arc(s, full, max_steps: 1)
    assert {:error, :retained_step_limit} = match_arc(s, full, retain_steps: 1)
  end

  test "prepared identity collisions refuse before integration and missing coverage fails" do
    {s, [g, _, b, {SRP, [sun: sun]}]} = fixture(0)

    {:ok, other} =
      AnalyticSun.prepare({Epoch.new!(0, :tdb), Epoch.new!(6100, :tdb)}, outputs: :position)

    fs = [g, b, {SRP, [sun: %{other | identity: sun.identity}]}]
    int = {DOP853, []}
    ref = Numerical.reference(s, fs, int, [120])
    assert {:ok, _} = ref
    assert ^ref = traced({1, 1}, fn -> Numerical.propagate_at(s, fs, int, [120]) end)

    assert {:error, {:outside_ephemeris_coverage, 10, 399, _}} =
             traced({0, 0}, fn -> Numerical.propagate(%{s | duration_s: 6100}, [g, b], int) end)
  end

  test "unprepared providers, extra switches, other scales, impulses and fleet stay scalar" do
    {s, [g, d, _, p] = full} = fixture(0)
    y = s.initial_state
    int = {DOP853, []}
    burn = ImpulsiveBurn.new!(:trim, Epoch.add(y.epoch, 45), {0.0, 0.01, 0.0}, y.frame)

    for {scene, fs} <- [{s, [g, {SRP, []}]}, {s, [g, p, p]}, {%{s | maneuvers: [burn]}, full}] do
      expected = Numerical.reference(scene, fs, int, [45, 120])

      assert ^expected =
               traced({0, 1}, fn -> Numerical.propagate_at(scene, fs, int, [45, 120]) end)
    end

    for scale <- [:tai, :utc] do
      epoch = Epoch.new!(0, scale)
      scene = %{s | initial_state: %{y | epoch: epoch}}

      {:ok, h} =
        AnalyticSun.prepare({Epoch.add(epoch, -1), Epoch.add(epoch, 6001)}, outputs: :position)

      fs = [g, {SRP, [sun: h]}]
      assert {:ok, _} = traced({0, 1}, fn -> Numerical.propagate_at(scene, fs, int, [120]) end)
    end

    tt = %{s | initial_state: %{y | epoch: Epoch.new!(0, :tt)}}

    assert {:error, :invalid_descriptor} =
             traced({0, 0}, fn -> Numerical.propagate(tt, full, int) end)

    assert {:error, :invalid_solar_radiation_pressure_configuration} =
             Numerical.propagate(s, [{SRP, [leap_seconds: :custom]}], int)

    row = %{scenario: s, forces: [g, d], integrator: int}

    assert {:ok, [{:ok, _}]} =
             traced({0, 0}, fn ->
               Numerical.propagate_many(Numerical.descriptor(s), [row], [y], [{0, 0, 0, 2}])
             end)
  end

  test "mission source uses one native arc for analytic third bodies and exponential drag" do
    {scene, _} = fixture(0)

    spec = %{
      "gravity" => "point_mass",
      "drag" => %{"area_m2" => 2.0, "coefficient" => 2.2},
      "third_body" => %{"analytic" => ["sun", "moon"]}
    }

    times = Enum.to_list(0..6000//60)

    assert {:ok, states, _} =
             traced({1, 0}, fn ->
               Orbital.Astro.Trajectory.Numerical.evaluate(spec, %{scenario: scene}, times)
             end)

    {_, [g, d, b, _]} = fixture(0)

    assert {:ok, %{states: ^states}} =
             Numerical.reference(scene, [g, d, b], {DOP853, [max_step_s: 120.0]}, times)
  end

  defmodule Rotating do
    def orientation_handle(h), do: h
    def bind_orientation(_, slot), do: slot
    def acceleration(_, _, _, _, _), do: {:error, :reached_force}
  end

  test "a repeated orientation alone triggers shared position setup before scalar forces" do
    {s, [_, _, b, _]} = fixture(0)
    {:ok, [body]} = Force.prepare_all([b], s, :acceleration)
    frame = {Rotating, {:uniform_rotation, 0.0, 0.0, 7.292115e-5}}
    direct = Force.compile([frame, body])
    shared = Force.compile([frame, body, frame])
    assert :scalar = NativeForces.encode([frame, body, frame])
    assert {:error, :reached_force} = direct.(-1.0, nil, nil)
    assert {:error, {:outside_ephemeris_coverage, 10, 399, -1.0}} = shared.(-1.0, nil, nil)
  end

  test "a refused partition differs from a stage coverage failure and preserves error order" do
    {s, [g, _, b, p]} = fixture(0)
    {:ok, c} = DOP853.prepare([])
    y = {{0.0, 0.0, 0.0}, s.initial_state.velocity_km_s}
    call = fn wire -> Native.propagate(y, {-1.0, 1.0}, wire, c.settings, [], [1.0]) end
    {:ok, direct} = Force.prepare_all([g, b], s, :acceleration)
    {:ok, shared} = Force.prepare_all([g, b, p], s, :acceleration)
    assert {:error, :invalid_position} = call.(NativeForces.encode(direct))
    {:environment, [sun, moon], models} = payload = NativeForces.encode(shared)
    assert {:error, {:outside_ephemeris_coverage, 10, 399, -1.0}} = call.(payload)
    assert :scalar = call.({:environment, [%{sun | pieces: []}, moon], models})
  end

  test "pressure geometry and exponential arithmetic retain their distinct errors" do
    {s, [g, _, _, p]} = fixture(0)
    inside = %{s | initial_state: %{s.initial_state | position_km: {6000.0, 0.0, 0.0}}}
    assert {:error, :observer_inside_occultation_body} = match_arc(inside, [g, p], @opts)

    provider =
      {Orbital.Astro.Environment.ExponentialAtmosphereProvider, [reference_altitude_km: 1.0e6]}

    assert {:error, {:environment_provider_error, :atmosphere_density_arithmetic}} =
             match_arc(s, [g, {AtmosphericDrag, [atmosphere_provider: provider]}], @opts)
  end
end
