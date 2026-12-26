defmodule Orbital.Evidence.ExternalTruth.MissionBaseline do
  @moduledoc false
  alias Orbital.Astro.{EarthOrientation, Scenario, Topocentric}
  alias Orbital.Astro.EarthOrientation.{Parameters, Series}

  alias Orbital.Foundation.{
    CentralBody,
    Epoch,
    Frame,
    OrbitElements,
    Spacecraft,
    SurfaceSite,
    Vector3
  }

  def orientation(b),
    do: Series.parse(b.source_bytes["finals2000A.all"], column_set: :bulletin_b, subdaily: [])

  def settings do
    [
      min_step_s: 0.001,
      max_step_s: 30.0,
      abs_position_km: 1.0e-8,
      abs_velocity_km_s: 1.0e-11,
      rel: 1.0e-13
    ]
  end

  def station(config, observed_fixed) do
    site =
      SurfaceSite.new!(
        "station",
        number(config, "target_latitude_deg"),
        number(config, "target_longitude_deg"),
        altitude_km: number(config, "target_altitude_m") / 1000
      )
      |> Topocentric.prepare(CentralBody.earth())

    Enum.map(observed_fixed, fn {t, r, v} ->
      {:ok, a} = Topocentric.look_angles(site, km(r), km(v))
      {t, a.range_km * 1000, a.elevation_deg}
    end)
  end

  def reference_rows(samples, key) do
    Enum.map(samples, fn row ->
      [r, v] = row[key]
      {row["elapsed_s"], r, v}
    end)
  end

  def rows(orbit, epoch) do
    Enum.map(orbit.states, fn s ->
      to_row(
        Epoch.diff(s.epoch, epoch),
        s.position_km,
        s.velocity_km_s
      )
    end)
  end

  def initial_epoch(utc) do
    Epoch.new!(
      NaiveDateTime.diff(NaiveDateTime.from_iso8601!(utc), ~N[2000-01-01 12:00:00]),
      :utc
    )
  end

  def scenario(config, epoch) do
    body =
      CentralBody.new!(:earth, number(config, "mu_m3_s2") / 1.0e9,
        equatorial_radius_km: number(config, "radius_m") / 1000,
        j2: number(config, "j2")
      )

    elements = %{
      semi_major_axis_km: number(config, "semi_major_axis_m") / 1000,
      inclination_deg: number(config, "inclination_deg"),
      raan_deg: number(config, "raan_deg"),
      argument_of_latitude_deg: number(config, "argument_of_latitude_deg"),
      eccentricity: 0
    }

    state =
      OrbitElements.to_state!(elements, body, epoch: epoch, frame: Frame.earth_inertial_j2000())

    Scenario.new!("j2_mission", Spacecraft.new!("spacecraft", 1), state,
      duration_s: number(config, "duration_s"),
      output_step_s: number(config, "sample_step_s"),
      central_body: body
    )
  end

  def terrestrial({t, r, v}, start, series, zero) do
    epoch = Epoch.add(start, t)

    {:ok, eop} =
      if zero,
        do: Parameters.new(Map.new(Parameters.fields(), &{&1, 0})),
        else: Series.parameters(series, epoch, :reject)

    {:ok, rot} = EarthOrientation.rotation(epoch, eop)
    {p, w} = EarthOrientation.state(EarthOrientation.from_eme2000(rot), km(r), km(v), :forward)
    to_row(t, p, w)
  end

  def km(list), do: Vector3.scale(List.to_tuple(list), 0.001)

  def to_row(t, r, v),
    do: {t, Tuple.to_list(Vector3.scale(r, 1000)), Tuple.to_list(Vector3.scale(v, 1000))}

  def number(config, key) do
    {value, ""} = Float.parse(Map.fetch!(config, key))
    value
  end
end
