defmodule Orbital.Events.GatewayTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.Crosslink, as: C
  alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform, Topocentric}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, SurfaceSite}
  @sky C.environment(0, 1, [{{0, 0, 1}, {1.5e8, 0, 0}, {0, 3.8e5, 0}}])
  @rad :math.pi() / 180
  test "station projection agrees with terrestrial look angles across Earth rotations" do
    {:ok, tl} = Timeline.prepare(:nominal, Epoch.new!(0, :tt), Epoch.new!(86400, :tt))

    site =
      Topocentric.prepare(SurfaceSite.new!(:g, 42, -115, altitude_km: 1.5), CentralBody.earth())

    for t <- 0..86400//3600 do
      epochs = {:tt, <<t::signed-native-64, 0::signed-native-64>>}
      {:ok, r} = FrameTransform.rotations(epochs, Frame.itrf(), Frame.gcrf(), tl)
      b = C.station(site, C.pack([{t}]), r)

      {:ok, pos} =
        FrameTransform.positions(C.pack([site.origin]), epochs, Frame.itrf(), Frame.gcrf(), tl)

      <<_::64, p::binary-size(24), _::binary>> = elem(b, 0)
      values = fn bin -> for <<x::float-native <- bin>>, do: x end
      for {x, y} <- Enum.zip(values.(p), values.(pos)), do: assert_in_delta(x, y, 1.0e-6)
      target = {6500, 100, 2000}

      {:ok, xyz} =
        FrameTransform.positions(C.pack([target]), epochs, Frame.itrf(), Frame.gcrf(), tl)

      sample =
        C.sample(C.ground(0.1), C.track(C.pack([{t}]) <> xyz <> C.pack([{0, 0, 0}])), b, @sky)

      {:ok, angles} = Topocentric.look_angles(site, target, {0, 0, 0})
      assert_in_delta sample.azimuth_rad, angles.azimuth_deg * @rad, 1.0e-9
      assert_in_delta sample.elevation_rad, angles.elevation_deg * @rad, 1.0e-9
      assert_in_delta sample.range_km, angles.range_km, 1.0e-6
    end
  end

  test "ground is second even when ids sort backwards, pass edges converge" do
    site = Topocentric.prepare(SurfaceSite.new!(:g, 0, 0), CentralBody.earth())

    scan = fn step ->
      grid = 0..1000//step
      times = for t <- grid, into: <<>>, do: <<t::float-native>>

      r =
        for t <- grid, into: <<>> do
          a = t * 7.292115e-5
          c = :math.cos(a)
          s = :math.sin(a)
          C.pack([{c, -s, 0, s, c, 0, 0, 0, 1}])
        end

      station = C.station(site, times, r)
      sat = C.track(C.pack(for t <- grid, do: {t, 7000, (t - 450) * 7, 0, 0, 7, 0}))

      [{{"z", "a"}, pass}] =
        C.gateways(C.ground(0.3), %{"z" => sat}, %{"a" => station}, @sky,
          columns: [:elevation_rad, :azimuth_rad, :sun_elevation_rad]
        )
        |> Enum.to_list()

      assert_in_delta C.at(pass, 0).sun_elevation_rad,
                      :math.pi() / 2 - C.at(pass, 0).time_s * 7.292115e-5,
                      1.0e-5

      hd(pass.windows)
    end

    a = scan.(10)
    b = scan.(2)
    assert_in_delta a.start_s, b.start_s, 1.0e-5
    assert_in_delta a.end_s, b.end_s, 1.0e-5
  end
end
