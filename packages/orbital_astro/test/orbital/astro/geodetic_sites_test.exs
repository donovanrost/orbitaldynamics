defmodule Orbital.Astro.GeodeticSitesTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{AccessGeometry, Topocentric}
  alias Orbital.Foundation.{CentralBody, SurfaceSite}
  @rad :math.pi() / 180

  test "geometric look angles and mask crossing times agree with Orekit in terrestrial coordinates" do
    for line <- File.stream!("test/fixtures/geodetic_sites.csv") |> Stream.drop(1) do
      [lat, lon, h, t, mask, x, y, z, az, el] =
        for s <- String.split(String.trim(line), ","), do: String.to_float(s)

      site = SurfaceSite.new!(:station, lat, lon, altitude_km: h)
      frame = Topocentric.prepare(site, CentralBody.earth())
      constants = AccessGeometry.site(site, CentralBody.earth())
      {:ok, look} = Topocentric.look_angles(frame, {x, y, z}, {0, 0, 0})
      assert_in_delta look.elevation_deg, el, 1.0e-9
      assert abs(:math.sin((look.azimuth_deg - az) * @rad / 2)) < 1.0e-9 * @rad / 2
      assert_in_delta AccessGeometry.fixed_elevation({x, y, z}, constants), el, 1.0e-9

      if mask >= 0 do
        sign = if t < 0, do: -1, else: 1

        {a, b} =
          Enum.reduce(1..45, {0.0, 1000.0}, fn _, {a, b} ->
            mid = (a + b) / 2
            phi = lat * @rad + sign * mid * 0.001
            r = 6978 * :math.cos(phi)
            p = {r * :math.cos(lon * @rad), r * :math.sin(lon * @rad), 6978 * :math.sin(phi)}
            if AccessGeometry.fixed_elevation(p, constants) > mask, do: {mid, b}, else: {a, mid}
          end)

        assert_in_delta sign * (a + b) / 2, t, 0.001
      end
    end
  end
end
