defmodule Orbital.Astro.PassGeometryTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{PassGeometry, Topocentric}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Vector3}

  test "common axes reproduce geodetic look angles, mounted attitude and az-el feed roll" do
    site = Topocentric.prepare({6378, 0, 0}, 0, 0)
    pos = {6878, 500, 400}
    vel = {0, 7, 0}
    state = StateVector.new!(pos, vel, Epoch.new!(0, :tdb), Frame.gcrf())
    callback = fn _ -> {state, %Prepared{matrix: {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}}} end
    {:ok, angles} = Topocentric.look_angles(site, pos, vel)

    for attitude <- [:nadir_fixed, :station_tracking, fn _ -> {1, 0, 0, 0} end] do
      g = PassGeometry.sampler(site, callback, attitude, :tracking).(0)
      assert_in_delta g.range_km, angles.range_km, 1.0e-10
      assert_in_delta g.elevation_deg, angles.elevation_deg, 1.0e-10
      {x, y, z} = g.spacecraft_axes
      assert_in_delta Vector3.dot(Vector3.cross(x, y), z), 1, 1.0e-12
      assert_in_delta Vector3.dot(elem(g.ground_axes, 2), g.los), -1, 1.0e-12
      if attitude == :station_tracking, do: assert_in_delta(Vector3.dot(z, g.los), 1, 1.0e-12)
    end

    overhead = fn _ -> {%{state | position_km: {6878, 0, 0}}, elem(callback.(0), 1)} end

    assert elem(PassGeometry.sampler(site, overhead, :nadir_fixed, :tracking).(0).ground_axes, 0) ==
             elem(site.basis, 0)

    axial_site = Topocentric.prepare({6878, 500, 401}, 0, 0)
    normal_state = fn _ -> {%{state | position_km: {6878, 500, 0}}, elem(callback.(0), 1)} end

    assert_raise ArgumentError, ~r/singular/, fn ->
      PassGeometry.sampler(axial_site, normal_state, :station_tracking, :enu_fixed).(0)
    end
  end
end
