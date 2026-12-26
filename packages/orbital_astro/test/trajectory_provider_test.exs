defmodule Orbital.Astro.Trajectory.ProviderTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, Propagators.Numerical, ForceModels.AtmosphericDrag}
  alias Orbital.Astro.Trajectory.{Provider, Hermite}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector, Vector3}

  defp context(perigee, e, step) do
    epoch = Epoch.new!(820_497_600, 125_000_000_000_001, :utc)
    speed = :math.sqrt(CentralBody.earth().mu_km3_s2 * (1 + e) / perigee)

    state =
      StateVector.new!(
        {perigee, 0, 0},
        {0, 0.6 * speed, 0.8 * speed},
        epoch,
        Frame.earth_inertial_j2000()
      )

    scenario =
      Scenario.new!("vehicle", Spacecraft.new!("vehicle", 250), state,
        duration_s: 247,
        output_step_s: step
      )

    %{scenario: scenario, epoch: epoch, duration: 247, step: step}
  end

  test "cubic samples agree with a tighter independent propagation on and off the check grid" do
    for {r, e, drag} <- [
          {6978, 0, false},
          {6628, 0, true},
          {6878, 0.74, false},
          {42164, 0, false}
        ] do
      ctx = context(r, e, 30)
      spec = %{"kind" => "numerical", "gravity" => "j2"}

      spec =
        if drag, do: Map.put(spec, "drag", %{"area_m2" => 2, "coefficient" => 2.2}), else: spec

      source = Provider.prepare!(spec, ctx)
      knots = Provider.states(source)
      evidence = source.assumptions["trajectory_provider"]
      assert hd(knots).epoch == ctx.epoch
      assert List.last(knots).epoch == Epoch.add(ctx.epoch, 247)
      assert evidence["max_position_residual_m"] < 0.1
      assert evidence["max_velocity_residual_m_s"] < 0.02
      craft = %{ctx.scenario.spacecraft | area_m2: 2.0, drag_coefficient: 2.2}

      forces =
        [{Numerical.Gravity, [degree: 2]}] ++ if(drag, do: [{AtmosphericDrag, []}], else: [])

      times = [0.125, 7.5, 15.0, 22.5, 29.999, 46.75, 206.125, 243.5]

      {:ok, direct} =
        Numerical.propagate_at(
          %{ctx.scenario | spacecraft: craft},
          forces,
          {Numerical.DOP853,
           [abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13, rel: 1.0e-14, max_step_s: 5.0]},
          times
        )

      for {s, t} <- Enum.zip(direct.states, times) do
        [a, b] = Enum.slice(knots, floor(t / 30), 2)

        sample =
          Hermite.sample(
            a,
            b,
            Epoch.diff(s.epoch, a.epoch),
            Epoch.diff(b.epoch, a.epoch),
            s.epoch
          )

        assert Vector3.norm(Vector3.subtract(sample.position_km, s.position_km)) * 1000 < 0.1
        assert Vector3.norm(Vector3.subtract(sample.velocity_km_s, s.velocity_km_s)) * 1000 < 0.02
      end
    end
  end

  test "analytic third bodies are explicit, ordered and carry prepared evidence" do
    ctx = context(42164, 0, 30)

    spec = fn names ->
      %{"kind" => "numerical", "gravity" => "point_mass", "third_body" => %{"analytic" => names}}
    end

    for names <- [["sun"], ["moon"], ["sun", "moon"]] do
      p = Provider.prepare!(spec.(names), ctx)
      evidence = p.assumptions["trajectory_provider"]["parameters"]
      assert evidence["third_body"]["analytic"] == names
      assert length(evidence["analytic_ephemerides"]) == length(names)
      assert Enum.all?(evidence["analytic_ephemerides"], &(&1["kind"] == "analytic"))
    end

    for names <- [[], ["moon", "moon"], ["other"]] do
      assert_raise Provider.Error, fn -> Provider.prepare!(spec.(names), ctx) end
    end
  end

  test "the solar and lunar GEO cubic follows a direct small-step integration" do
    alias Orbital.Astro.Environment.Ephemeris
    alias Orbital.Astro.ForceModels.ThirdBody
    ctx = context(42164, 0, 30)
    bytes = File.read!(Path.join(__DIR__, "fixtures/ephemeris/de440s-excerpt.bsp"))

    source =
      Provider.prepare!(
        %{
          "kind" => "numerical",
          "gravity" => "j2",
          "third_body" => %{"spk_base64" => Base.encode64(bytes)}
        },
        ctx
      )

    knots = Provider.states(source)
    {:ok, kernel} = Ephemeris.load({:binary, bytes})

    bodies =
      for {target, gm} <- Orbital.Astro.Trajectory.Numerical.third_body_gm() do
        {:ok, position} =
          Ephemeris.prepare(kernel, target, :earth, {ctx.epoch, Epoch.add(ctx.epoch, 250)},
            axes: :eci_j2000,
            outputs: :position
          )

        {position, gm, kernel.sha256}
      end

    forces = [{Numerical.Gravity, [degree: 2]}, {ThirdBody, bodies}]
    offsets = [1.5, 42.125, 180.75, 243.25]

    {:ok, direct} =
      Numerical.propagate_at(ctx.scenario, forces, {Numerical.DOP853, [max_step_s: 3.0]}, offsets)

    for {s, t} <- Enum.zip(direct.states, offsets) do
      [a, b] = Enum.slice(knots, floor(t / 30), 2)

      sample =
        Hermite.sample(a, b, Epoch.diff(s.epoch, a.epoch), Epoch.diff(b.epoch, a.epoch), s.epoch)

      assert Vector3.norm(Vector3.subtract(sample.position_km, s.position_km)) < 1.0e-7
      assert Vector3.norm(Vector3.subtract(sample.velocity_km_s, s.velocity_km_s)) < 1.0e-8
    end
  end

  test "a coarse perigee grid and either separately tightened tolerance fail closed" do
    spec = %{"kind" => "numerical", "gravity" => "j2"}

    for {h, options} <- [
          {60, %{}},
          {30, %{"position_tolerance_m" => 0.001}},
          {30, %{"velocity_tolerance_m_s" => 1.0e-6}}
        ] do
      error =
        assert_raise Provider.Error, fn ->
          Provider.prepare!(Map.merge(spec, options), context(6878, 0.74, h))
        end

      assert {:reconstruction_tolerance_exceeded, p, v} = error.reason

      assert p > Map.get(options, "position_tolerance_m", 1.0) or
               v > Map.get(options, "velocity_tolerance_m_s", 0.1)
    end
  end
end
