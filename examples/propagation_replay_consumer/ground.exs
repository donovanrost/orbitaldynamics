defmodule PropagationReplay do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation
  @fixtures Path.expand("../../packages/orbital_astro/test/fixtures", __DIR__)
  alias Orbital.Astro.{Scenario, ForceModels.AtmosphericDrag, ForceModels.ThirdBody}
  alias Orbital.Astro.Environment.{AnalyticSun, AnalyticMoon, Ephemeris}
  alias Orbital.Astro.ForceModels.SolarRadiationPressure, as: SRP
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}

  def inputs(origin) do
    craft =
      Spacecraft.new!(:probe, 250.0,
        area_m2: 2.0,
        drag_coefficient: 2.2,
        solar_radiation_pressure_area_m2: 2.0,
        solar_radiation_pressure_coefficient: 1.3
      )

    epoch = Epoch.new!(origin, :tdb)

    state =
      StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.55, 0.0}, epoch, Frame.earth_inertial_j2000())

    scenario = Scenario.new!(:probe, craft, state, duration_s: 6000, output_step_s: 60)
    span = {epoch, Epoch.add(epoch, 6000)}
    gm = Orbital.Astro.Trajectory.Numerical.third_body_gm()

    bodies =
      for {key, mod} <- [sun: AnalyticSun, moon: AnalyticMoon] do
        {:ok, h} =
          if origin == 0 do
            mod.prepare(span, outputs: :position)
          else
            {:ok, k} = Ephemeris.load(Path.join(@fixtures, "ephemeris/de440s-excerpt.bsp"))
            Ephemeris.prepare(k, key, :earth, span, axes: :eci_j2000, outputs: :position)
          end

        {h, gm[key], "gm_de440.tpc"}
      end

    opts = [sun: elem(hd(bodies), 0)]

    forces = [
      {Numerical.Gravity, [degree: 0]},
      {AtmosphericDrag, []},
      {ThirdBody, bodies},
      {SRP, opts}
    ]

    {scenario, forces, opts[:sun]}
  end

  def integrator(retain \\ 4096), do: {Numerical.DOP853, [max_step_s: 60, retain_steps: retain]}

  def timeline(t) do
    first = floor((t - 100) / 86400 + 51544.5) - 1

    data =
      File.stream!(Path.join(@fixtures, "earth_orientation/observed_2024.txt"))
      |> Enum.take(5)
      |> Enum.with_index(first)
      |> Enum.map_join(fn {<<_::binary-size(12), rest::binary>>, mjd} ->
        d = Date.add(~D[1858-11-17], mjd)
        col = fn x -> String.pad_leading(to_string(x), 2) end

        String.pad_leading(to_string(rem(d.year, 100)), 2, "0") <>
          col.(d.month) <> col.(d.day) <> " " <> to_string(mjd) <> rest
      end)

    {:ok, s} = EarthOrientation.Series.parse(data, subdaily: [])
    a = Epoch.new!(t, :tdb)
    {:ok, tl} = EarthOrientation.Timeline.prepare(s, Epoch.add(a, -1), Epoch.add(a, 6001))

    {s, tl}
  end

  def edges(a) do
    zero = Epoch.convert!(a, :tai)
    for k <- 0..600, do: Epoch.diff(Epoch.convert!(Epoch.add(a, 10 * k), :tai), zero)
  end

  def at(a, elapsed), do: Epoch.convert!(Epoch.add(Epoch.convert!(a, :tai), elapsed), :tdb)

  def rows(name, t) do
    Path.join(__DIR__, "src/#{name}.#{t}")
    |> File.stream!()
    |> Enum.map(fn row ->
      for value <- String.split(row, [",", " ", "\n"], trim: true) do
        {x, ""} = Float.parse(value)
        x
      end
    end)
  end
end
