defmodule Orbital.Events.EventDetectors.EarthOrientationGeometryTest do
  use ExUnit.Case, async: true

  alias Orbital.Astro.{AccessGeometry, FrameTransform, SphericalScene}
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.Events.EventDetectors.GroundTrackCrossings
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite, Vector3}

  test "polar motion contributes to the terrestrial latitude margin rate" do
    {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
    frame = Frame.earth_inertial_j2000()
    scene = SphericalScene.new!(CentralBody.earth(), frame, :utc, {CachedEnvironment, dataset})

    event =
      Orbital.Events.EventDetectors.Geometry.latitude("latitude", scene, 0,
        value_tolerance: 1.0e-10
      )

    sample = fn offset ->
      epoch = Epoch.new!(820_550_849.5 + offset, :utc)
      state = StateVector.new!({7000, 0, 1000}, {0, 0, 0}, epoch, frame)
      event.evaluate.(state)
    end

    {:ok, _, rate, _} = sample.(0)
    {:ok, before, _, _} = sample.(-0.5)
    {:ok, later, _, _} = sample.(0.5)
    # With zero inertial velocity the polar-motion correction supplies the entire
    # analytic rate, about -1.16e-10/s (0.83 mm/s of northward speed in magnitude).
    assert abs(rate) > 1.0e-10
    # The rate omits celestial intermediate pole motion; the tolerance covers its
    # contribution to the finite difference (about 8e-12/s at this epoch).
    assert_in_delta rate, later - before, 1.0e-11
  end

  test "campaign ground coordinates, site range, elevation and inertial direction agree with ITRF" do
    {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
    {:ok, timeline} = SourceBoundProvider.timeline(dataset)
    body = CentralBody.earth()
    site = SurfaceSite.new!(:prime, 0, 0)
    frame = Frame.earth_inertial_j2000()
    context = SphericalScene.new!(body, frame, :utc, {CachedEnvironment, dataset})

    {:ok, crossing} =
      GroundTrackCrossings.search_geometry(
        [frame: :body_fixed, earth_rotation_provider: {SourceBoundProvider, [dataset: dataset]}],
        []
      )

    for t <- [820_497_600.0, 820_550_849.5, 820_756_800.0] do
      state = StateVector.new!({-1500, 6800, 1200}, {-7.1, -1.5, 0}, Epoch.new!(t, :utc), frame)
      {:ok, %{state: terrestrial}} = FrameTransform.transform(state, Frame.itrf(), body, timeline)
      {x, y, z} = terrestrial.position_km
      ray = Vector3.subtract(terrestrial.position_km, {6378.137, 0, 0})
      range = Vector3.norm(ray)
      expected_elevation = SphericalScene.degrees(:math.asin(elem(ray, 0) / range))

      {:ok, lat, lon, evidence} = crossing.(state)
      assert evidence.coordinate_model == :wgs84_geodetic

      {expected_lat, _, _} =
        Orbital.Foundation.Ellipsoid.from_cartesian(CentralBody.surface(body), {x, y, z})

      assert_in_delta lat, expected_lat, 1.0e-9

      assert_in_delta lon, SphericalScene.degrees(:math.atan2(y, x)), 1.0e-9

      {:ok, elevation} =
        AccessGeometry.elevation(state, AccessGeometry.site(site, body), timeline)

      assert_in_delta elevation, expected_elevation, 1.0e-9
      {:ok, scene} = SphericalScene.at(context, state, site)
      assert_in_delta scene.elevation_deg, expected_elevation, 1.0e-9
      assert_in_delta scene.slant_range_km, range, 1.0e-6

      site_state = %{terrestrial | position_km: {6378.137, 0, 0}}
      {:ok, %{state: inertial_site}} = FrameTransform.transform(site_state, frame, body, timeline)
      apparent = Vector3.add(state.position_km, Vector3.scale(scene.target_direction, range))
      assert Vector3.norm(Vector3.subtract(apparent, inertial_site.position_km)) < 1.0e-6
    end
  end
end
