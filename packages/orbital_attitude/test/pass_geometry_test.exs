defmodule Orbital.Attitude.PassGeometryTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.PassGeometry
  alias Orbital.Astro.Topocentric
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

  test "spacecraft frames carry the inertial attitude and orbital normal into tilted terrestrial axes" do
    alias Orbital.Foundation.Quaternion
    alias Orbital.Astro.EarthOrientation.Matrix
    site = Topocentric.prepare({6378, 0, 0}, 0, 0)
    state = StateVector.new!({6800, 0, 0}, {0, 7.5, 0}, Epoch.new!(0, :tt), Frame.gcrf())
    spin = Quaternion.from_euler("ZXY", {30, 15, 0})
    # Construct the coordinate-transform matrix independently from rotated basis columns.
    rotated = fn v -> Quaternion.rotate(spin, v) end

    transform = %Prepared{
      matrix: Matrix.transpose({rotated.({1, 0, 0}), rotated.({0, 1, 0}), rotated.({0, 0, 1})})
    }

    at = fn _ -> {state, transform} end
    nadir = PassGeometry.sampler(site, at, :nadir_fixed, :enu_fixed).(0)
    assert_vector(elem(nadir.spacecraft_axes, 2), rotated.({-1, 0, 0}))
    assert_vector(elem(nadir.spacecraft_axes, 1), rotated.({0, 0, -1}))

    attitude = Quaternion.from_euler("XYZ", {15, 25, 35})
    body = PassGeometry.sampler(site, at, fn _ -> attitude end, :enu_fixed).(0)

    for {basis, i} <- Enum.with_index([{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]) do
      assert_vector(elem(body.spacecraft_axes, i), rotated.(Quaternion.rotate(attitude, basis)))
    end

    tracked = PassGeometry.sampler(site, at, :station_tracking, :enu_fixed).(0)
    normal = rotated.({0, 0, 1})

    projection =
      Vector3.subtract(normal, Vector3.scale(tracked.los, Vector3.dot(normal, tracked.los)))

    assert_vector(
      elem(tracked.spacecraft_axes, 0),
      Vector3.scale(projection, 1 / Vector3.norm(projection))
    )

    assert_vector(elem(tracked.spacecraft_axes, 2), tracked.los)
  end

  test "prepared pass geometry follows the state frame and enforces the shared span" do
    alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform}
    site = Topocentric.prepare({6378, 0, 0}, 0, 0)
    {:ok, timeline} = Timeline.prepare(:nominal, Epoch.new!(0, :tt), Epoch.new!(86400, :tt))

    for frame <- [Frame.gcrf(), Frame.earth_inertial_j2000()] do
      at = fn t -> StateVector.new!({6878, 0, 0}, {0, 7.6, 0}, Epoch.new!(t, :tt), frame) end
      geometry = PassGeometry.oriented_sampler(site, at, timeline, :nadir_fixed, :tracking)

      exact = fn t ->
        state = at.(t)
        {:ok, p, _} = Timeline.parameters(timeline, state.epoch)
        {:ok, transform} = FrameTransform.prepare(frame, Frame.itrf(), state.epoch, p)
        {state, transform}
      end

      a = geometry.(12345)
      b = PassGeometry.sampler(site, exact, :nadir_fixed, :tracking).(12345)
      assert_in_delta a.range_km, b.range_km, 7.0e-11
      assert_in_delta a.elevation_deg, b.elevation_deg, 8.0e-12

      for key <- [:ground_axes, :spacecraft_axes], i <- 0..2 do
        assert_in_delta Vector3.norm(Vector3.subtract(elem(a[key], i), elem(b[key], i))),
                        0,
                        1.0e-14
      end

      assert_raise ArgumentError, ~r/outside_cip_table/, fn -> geometry.(86401) end
    end
  end

  test "physical sampler reports prediction, frame and epoch errors at the queried state" do
    alias Orbital.Astro.EarthOrientation.{Series, Timeline}

    path =
      Path.expand("../../orbital_astro/test/fixtures/earth_orientation/prediction.txt", __DIR__)

    {:ok, series} = Series.parse(File.read!(path))
    epoch = Epoch.new!((61377.5 - 51544.5) * 86400, :utc)
    {:ok, timeline} = Timeline.prepare(series, epoch, epoch, predicted: :reject)
    site = Topocentric.prepare({6378, 0, 0}, 0, 0)
    state = StateVector.new!({6800, 0, 0}, {0, 7.6, 0}, epoch, Frame.gcrf())

    geometry = fn state, source ->
      PassGeometry.oriented_sampler(site, fn _ -> state end, source, :nadir_fixed, :tracking).(0)
    end

    assert_raise ArgumentError, ~r/observed_eop_required/, fn -> geometry.(state, timeline) end

    assert_raise ArgumentError, ~r/unsupported_frame_transform/, fn ->
      geometry.(%{state | frame: Frame.itrf()}, Timeline.nominal())
    end

    assert_raise ArgumentError, ~r/invalid_input/, fn ->
      geometry.(%{state | epoch: nil}, timeline)
    end
  end

  defp assert_vector(a, b), do: assert_in_delta(Vector3.norm(Vector3.subtract(a, b)), 0, 1.0e-12)
end
