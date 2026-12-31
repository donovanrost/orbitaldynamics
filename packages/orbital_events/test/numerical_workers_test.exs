defmodule Orbital.Events.NumericalWorkersTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Numerical.{DOP853, Gravity, DenseEphemeris}
  alias Orbital.Foundation.{StateVector, Epoch, Frame, Spacecraft}
  alias Orbital.Events.{AccessCase, Events.Products}

  defp args(:environment) do
    alias Orbital.Astro.Environment.{AnalyticSun, AnalyticMoon}
    alias Orbital.Astro.ForceModels.{ThirdBody, AtmosphericDrag, SolarRadiationPressure}
    [base, _, _] = args(0)
    epoch = Epoch.new!(0, :tdb)
    span = {epoch, Epoch.add(epoch, 6000)}
    gm = Orbital.Astro.Trajectory.Numerical.third_body_gm()

    bodies =
      for {key, mod} <- [sun: AnalyticSun, moon: AnalyticMoon] do
        {:ok, h} = mod.prepare(span, outputs: :position)
        {h, gm[key], "gm_de440.tpc"}
      end

    craft =
      Spacecraft.new!(:probe, 250.0,
        area_m2: 2.0,
        drag_coefficient: 2.2,
        solar_radiation_pressure_area_m2: 2.0,
        solar_radiation_pressure_coefficient: 1.3
      )

    scene = %{
      base
      | initial_state: %{base.initial_state | epoch: epoch},
        spacecraft: craft,
        duration_s: 6000
    }

    forces = [
      {Gravity, []},
      {AtmosphericDrag, []},
      {ThirdBody, bodies},
      {SolarRadiationPressure, [sun: elem(hd(bodies), 0)]}
    ]

    [scene, forces, {DOP853, [max_step_s: 60, retain_steps: 4096]}]
  end

  defp args(degree) do
    initial =
      StateVector.new!(
        {7000.0, 0.0, 0.0},
        {0.0, 7.55, 0.0},
        Epoch.new!(0, 123_456_789_123_456, :tdb),
        Frame.earth_inertial_j2000()
      )

    scenario =
      Scenario.new!(:orbit, Spacecraft.new!(:sat, 5.0), initial,
        duration_s: 12000,
        output_step_s: 60
      )

    [scenario, [{Gravity, [degree: degree]}], {DOP853, [retain_steps: 2048]}]
  end

  defp station, do: [ground_station: AccessCase.site(30), earth_orientation: :synthetic]

  test "retained gravity arcs drive the same access and eclipse events as scalar" do
    for d <- [0, 2] do
      {:ok, tr} = apply(Numerical, :propagate, args(d))
      {:ok, ref} = apply(Numerical, :reference, args(d) ++ [:uniform])
      assert is_binary(tr.assumptions.dense_ephemeris.segments)
      assert {:ok, [_ | _]} = access = Products.access(ref, station())

      shadow = [
        central_body: Orbital.Foundation.CentralBody.earth(),
        sun_direction: {1.0, 0.0, 0.0}
      ]

      assert {:ok, [_ | _]} = eclipse = Products.eclipse_cylindrical(ref, shadow)
      assert access === Products.access(tr, station())
      assert eclipse === Products.eclipse_cylindrical(tr, shadow)
    end
  end

  test "the first finite-disk eclipse agrees on retained native and scalar histories" do
    [scene, forces, int] = args(:environment)
    {_, opts} = List.last(forces)
    {:ok, tr} = Numerical.propagate(scene, forces, int)
    {:ok, ref} = Numerical.reference(scene, forces, int, :uniform)
    assert is_binary(tr.assumptions.dense_ephemeris.segments)
    assert {:ok, [first | _]} = events = Products.eclipse(ref, opts)
    assert events === Products.eclipse(tr, opts)
    assert_in_delta Epoch.to_seconds(first.starts_at), 608.9517328521699, 1.0e-4
  end

  @tag :integration
  test "independent peers exchange dense arcs, swap placement and retry after a lost result" do
    [a, b] =
      for _ <- 1..2 do
        {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
        on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
        :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
        {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_events])
        peer
      end

    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])

    for {producer, consumer} <- [{a, b}, {b, a}], d <- [0, 2, :environment] do
      {:ok, tr} = apply(Numerical, :propagate, args(d))
      assert {:ok, ^tr} = remote = :peer.call(producer, Numerical, :propagate, args(d))

      assert :erlang.term_to_binary(remote, [:deterministic]) ==
               :erlang.term_to_binary({:ok, tr}, [:deterministic])

      dense = tr.assumptions.dense_ephemeris

      assert :peer.call(consumer, DenseEphemeris, :at, [dense, 90.25]) ===
               DenseEphemeris.at(dense, 90.25)

      assert :peer.call(consumer, Products, :access, [tr, station()]) ===
               Products.access(tr, station())

      [s, f, _] = args(d)

      assert {:error, :max_steps_exceeded} =
               :peer.call(producer, Numerical, :propagate, [s, f, {DOP853, [max_steps: 1]}])
    end

    # Discard completed work before publication. Reissue the same inputs on the survivor.
    {:ok, _} = :peer.call(a, Numerical, :propagate, args(2))
    {:ok, _} = :peer.call(a, Numerical, :propagate, args(:environment))
    :ok = :peer.stop(a)

    assert :peer.call(b, Numerical, :propagate, args(:environment)) ===
             apply(Numerical, :propagate, args(:environment))

    assert :peer.call(b, Numerical, :propagate, args(2)) === apply(Numerical, :propagate, args(2))
  end
end
