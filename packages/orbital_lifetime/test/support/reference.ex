defmodule Orbital.Lifetime.Reference do
  alias Orbital.Lifetime.{Decay, Orbit, Drag, Forecast}
  alias Orbital.Foundation.{Epoch, Frame, OrbitElements, CentralBody, Spacecraft}
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Orbital.Astro.Environment.{AnalyticSun, Ephemeris, NRLMSISE00}
  alias Orbital.Astro.ForceModels.{AtmosphericDrag, ThirdBody, SolarRadiationPressure}
  @epoch Date.diff(~D[2026-07-01], ~D[2000-01-01]) * 86400 - 43200
  @arc 90 * 86400

  def backend, do: if(NRLMSISE00.Native.available?(), do: :native, else: :elixir)

  def context do
    w = Forecast.weather!(Forecast.shipped(), "nominal", @epoch + @arc)

    Decay.prepare(
      %{epoch: @epoch, limit: @arc, backend: backend(), step: 1, resolution: 1, floor: 120, w: w},
      w
    )
  end

  def state(p, e, i) do
    OrbitElements.to_state!(
      %{
        semi_major_axis_km: (Orbit.radius() + p) / (1 - e),
        eccentricity: e,
        inclination_deg: i,
        raan_deg: 23.0,
        argument_of_periapsis_deg: 40.0,
        true_anomaly_deg: 0.0,
        argument_of_latitude_deg: 40.0
      },
      CentralBody.earth(),
      epoch: Epoch.new!(@epoch, :utc),
      frame: Frame.earth_inertial_j2000()
    )
  end

  def extra do
    {:ok, k} = Ephemeris.load("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")

    {:ok, moon} =
      Ephemeris.prepare(
        k,
        :moon,
        :earth,
        {Epoch.new!(@epoch - 1000), Epoch.new!(@epoch + @arc + 1000)},
        axes: :eci_j2000,
        outputs: :position
      )

    [
      {ThirdBody,
       [{%AnalyticSun{}, 132_712_440_041.27942, "DE440"}, {moon, 4902.800118, "DE440"}]},
      {SolarRadiationPressure, []}
    ]
  end

  def fly(c, state, b, duration, extra \\ []) do
    craft =
      Spacecraft.new!(:test, 1.0,
        area_m2: b / 2.2,
        drag_coefficient: 2.2,
        solar_radiation_pressure_area_m2: b / 2.2,
        solar_radiation_pressure_coefficient: 1.3
      )

    sc = Scenario.new!(:check, craft, state, duration_s: duration, output_step_s: duration)

    provider =
      {NRLMSISE00,
       [
         weather: c.w,
         backend: c.backend,
         body_frame: {:uniform_rotation, Epoch.new!(@epoch, :utc), 0, Drag.omega()}
       ]}

    forces = [
      {Numerical.Gravity, [degree: 2]},
      {AtmosphericDrag, [atmosphere_provider: provider]} | extra
    ]

    {:ok, tr} =
      Numerical.propagate_at(sc, forces, {Numerical.DOP853, [max_step_s: 180]}, [duration])

    List.last(tr.states)
  end

  def compare({p, e, i, b}, extra \\ []) do
    c = context()
    s = state(p, e, i)
    initial = Orbit.mean(s)
    r = Decay.run(c, initial, b)
    last = Orbit.mean(fly(c, s, b, c.limit, extra))

    {p, initial.a - last.a, initial.a - r.state.a, Orbit.perigee(initial) - Orbit.perigee(last),
     Orbit.perigee(initial) - Orbit.perigee(r.state)}
  end

  # Reconstruct an osculating apogee state by iterating out the short-period
  # terms. This allows the numerical test to start at the requested mean orbit.
  def osculating(target) do
    {s, _} =
      Enum.reduce(1..5, {nil, target}, fn _, {_, guess} ->
        state =
          OrbitElements.to_state!(
            %{
              semi_major_axis_km: guess.a,
              eccentricity: Orbit.eccentricity(guess),
              inclination_deg: guess.i * 180 / :math.pi(),
              raan_deg: guess.node * 180 / :math.pi(),
              argument_of_periapsis_deg: :math.atan2(guess.y, guess.x) * 180 / :math.pi(),
              true_anomaly_deg: 180.0
            },
            CentralBody.earth(),
            epoch: Epoch.new!(@epoch, :utc),
            frame: Frame.earth_inertial_j2000()
          )

        mean = Orbit.mean(state)
        {state, Map.new(guess, fn {k, v} -> {k, v + target[k] - mean[k]} end)}
      end)

    s
  end

  def terminal(c, s, b, t \\ 0.0) do
    hp = Orbit.perigee(Orbit.mean(s))

    cond do
      hp <= c.floor ->
        {:reentered, t}

      t >= c.limit ->
        {:censored, t}

      true ->
        dt =
          cond do
            hp > 220 -> 86400
            hp > 180 -> 7200
            hp > 150 -> 900
            true -> 60
          end

        dt = min(c.limit - t, dt)
        terminal(c, fly(c, s, b, dt), b, t + dt)
    end
  end
end
