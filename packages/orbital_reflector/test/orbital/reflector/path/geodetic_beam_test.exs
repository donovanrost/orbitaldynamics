defmodule Orbital.Reflector.Path.GeodeticBeamTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{CentralBody, Ellipsoid, Epoch, Frame, Pointing, StateVector, Vector3}
  alias Orbital.Astro.{SphericalScene, SurfaceCap}
  alias Orbital.Astro.Environment.FixedEnvironment
  alias Orbital.Reflector.Path.{BeamIntervals, Checks.ReflectedBeam}

  defp evaluate(position, target, sun, lat, lon) do
    frame = Frame.earth_inertial_j2000()
    epoch = Epoch.new!(0, :utc)

    env =
      FixedEnvironment.new!(frame, epoch,
        sun_direction: sun,
        rotation_angle_rad: 0,
        rotation_rate_rad_s: 0,
        starts_at_s: -1,
        ends_at_s: 1
      )

    scene = SphericalScene.new!(CentralBody.earth(), frame, :utc, {FixedEnvironment, env})
    beam = Orbital.Foundation.Arguments.unit!(Vector3.subtract(target, position), "beam")

    config = %{
      "mirror_normal_body" => Tuple.to_list(Vector3.add(sun, beam)),
      "back_face_behavior" => "two_sided_reflecting_by_assumption",
      "solar_angular_radius_deg" => 0.01,
      "beam_padding_deg" => 0,
      "exclusion_regions" => [
        %{"id" => "disk", "latitude_deg" => lat, "longitude_deg" => lon, "radius_km" => 25}
      ]
    }

    {:ok, session, _} = ReflectedBeam.prepare(nil, scene, config)
    state = StateVector.new!(position, {0, 0, 0}, epoch, frame)
    mode = %{"parameters" => %{"optical_behavior" => "reflecting"}}
    ReflectedBeam.evaluate(state, Pointing.new!(frame, {1, 0, 0, 0}), mode, session)
  end

  test "a ray at the southern geodesic boundary reaches the disk even at the old hidden horizon" do
    # GeographicLib Direct, 25 km due south of 45 degrees.
    lat = 44.775037391952786
    shape = Ellipsoid.wgs84()
    edge = Ellipsoid.to_cartesian(shape, lat, 0, 0)
    surface = SurfaceCap.new(shape)
    disk = SurfaceCap.disk(surface, 45, 0, 25)
    overhead = Ellipsoid.to_cartesian(shape, lat, 0, 600)
    old = Vector3.scale(Ellipsoid.normal(45, 0), 6378.1363)

    assert Vector3.norm(Vector3.cross(Vector3.subtract(old, overhead), Ellipsoid.normal(lat, 0))) >
             46

    grazing = Vector3.scale(Ellipsoid.normal(20.35, 0), 7000)
    assert Vector3.dot(Vector3.subtract(grazing, edge), Ellipsoid.normal(lat, 0)) > 5
    assert 45 - 20.35 > SphericalScene.degrees(:math.acos(6378.1363 / 7000) + 25 / 6378.1363)
    refute BeamIntervals.hidden_margin([disk], grazing, 0, surface, 0)

    for observer <- [overhead, grazing] do
      assert {:ok, result} = evaluate(observer, edge, {0, 1, 0}, 45, 0)
      assert [%{status: :violated}] = result.checks
      assert_in_delta result.metrics["central_ray_hit"]["latitude_deg"], lat, 1.0e-8
    end
  end

  test "the same site is protected at the poles and across the antimeridian" do
    shape = Ellipsoid.wgs84()

    for lat <- [-90, -89.999, 0, 89.999, 90], lon <- [-180, 180] do
      site = Ellipsoid.to_cartesian(shape, lat, -lon, 0)
      position = Ellipsoid.to_cartesian(shape, lat, -lon, 600)
      assert {:ok, result} = evaluate(position, site, {0, 1, 0}, lat, lon)
      assert [%{status: :violated}] = result.checks
      assert_in_delta result.metrics["central_ray_hit"]["latitude_deg"], lat, 1.0e-9
    end
  end

  test "a Sun above the polar limb is not hidden by the equatorial sphere" do
    angle = SphericalScene.radians(65.63)
    sun = {-:math.cos(angle), 0, :math.sin(angle)}

    assert 65.63 + 0.01 <
             SphericalScene.degrees(:math.asin(6378.1363 / 7000)) - ReflectedBeam.guard_deg()

    surface = SurfaceCap.new(Ellipsoid.wgs84())
    scaled_sun = SurfaceCap.scaled(surface, sun)
    assert SurfaceCap.separation(scaled_sun, {-1, 0, 0}) > :math.asin(surface.a / 7000)

    assert {:ok, result} = evaluate({7000, 0, 0}, {6378.137, 0, 0}, sun, 0, 0)
    assert [%{status: :violated}] = result.checks

    assert {:error, :spacecraft_inside_reference_body} =
             evaluate({6378.1365, 0, 0}, {6378, 0, 0}, sun, 0, 0)
  end

  test "seeded position balls and rotating axes never certify a sampled visible disk" do
    :rand.seed(:exsss, {41, 12, 71})
    surface = SurfaceCap.new(Ellipsoid.wgs84())

    for lat <- [-90, -89.999, 0, 45, 89.999, 90], lon <- [-180, 180] do
      disk = SurfaceCap.disk(surface, lat, lon, 25)

      refute BeamIntervals.hidden_margin(
               [disk],
               Vector3.scale(disk.point, 1.1),
               10,
               surface,
               0.01
             )

      count =
        for _ <- 1..100, reduce: 0 do
          n ->
            center =
              Vector3.scale(
                Ellipsoid.normal(180 * :rand.uniform() - 90, 360 * :rand.uniform() - 180),
                7000
              )

            if BeamIntervals.hidden_margin([disk], center, 40, surface, 0.03) do
              for i <- 0..60 do
                t = i / 60
                {x, y, z} = Vector3.add(center, {0, 40 * (2 * t - 1), 0})
                c = :math.cos(0.03 * t)
                s = :math.sin(0.03 * t)
                pos = SurfaceCap.scaled(surface, {c * x - s * z, y, s * x + c * z})

                assert SurfaceCap.separation(pos, disk.axis) >
                         :math.acos(surface.a / Vector3.norm(pos)) + disk.angle
              end

              n + 1
            else
              n
            end
        end

      assert count > 50
    end
  end
end
