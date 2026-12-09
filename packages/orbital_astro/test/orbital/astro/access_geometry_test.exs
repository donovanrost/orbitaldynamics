defmodule Orbital.Astro.AccessGeometryTest do
  use ExUnit.Case, async: true

  alias Orbital.{
    Astro.AccessGeometry,
    Foundation.CentralBody,
    Foundation.Epoch,
    Foundation.Frame,
    Foundation.SurfaceSite,
    Foundation.StateVector
  }

  test "computes high elevation for a spacecraft directly above a station" do
    earth = CentralBody.earth()
    station = SurfaceSite.new!(:equator, 0.0, 0.0)
    state = state({earth.equatorial_radius_km + 500.0, 0.0, 0.0})

    assert_in_delta elevation(state, station, earth), 90.0, 1.0e-9
    assert elevation(state, station, earth) >= station.minimum_elevation_deg
  end

  test "computes negative elevation for a spacecraft on the opposite side of Earth" do
    earth = CentralBody.earth()
    station = SurfaceSite.new!(:equator, 0.0, 0.0)
    state = state({-(earth.equatorial_radius_km + 500.0), 0.0, 0.0})

    assert elevation(state, station, earth) < 0.0
    refute elevation(state, station, earth) >= station.minimum_elevation_deg
  end

  test "respects minimum elevation threshold" do
    earth = CentralBody.earth()
    station = SurfaceSite.new!(:equator, 0.0, 0.0, minimum_elevation_deg: 80.0)
    state = state({earth.equatorial_radius_km + 500.0, 1_000.0, 0.0})

    refute elevation(state, station, earth) >= station.minimum_elevation_deg
  end

  defp elevation(state, station, earth) do
    {:ok, timeline} = Orbital.Astro.EarthOrientation.Timeline.for_states(:nominal, [state])

    {:ok, elevation} =
      AccessGeometry.elevation(state, AccessGeometry.site(station, earth), timeline)

    elevation
  end

  defp state(fixed_position) do
    alias Orbital.Astro.EarthOrientation
    epoch = Epoch.new!(0.0, :tdb)
    frame = Frame.earth_inertial_j2000()

    {:ok, rotation} =
      EarthOrientation.Timeline.rotation_at(EarthOrientation.Timeline.nominal(), epoch, frame)

    position_km = EarthOrientation.position(rotation, fixed_position, :inverse)

    StateVector.new!(
      position_km,
      {0.0, 0.0, 0.0},
      epoch,
      frame
    )
  end
end
