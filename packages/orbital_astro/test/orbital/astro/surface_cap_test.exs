defmodule Orbital.Astro.SurfaceCapTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.SurfaceCap
  alias Orbital.Foundation.{Ellipsoid, Vector3}

  test "GeographicLib geodesic boundaries fit both enclosures" do
    shape = Ellipsoid.wgs84()
    surface = SurfaceCap.new(shape)

    rows =
      Path.expand("../../fixtures/surface_caps.csv", __DIR__) |> File.stream!() |> Enum.drop(1)

    assert length(rows) == 64

    for row <- rows do
      [lat, lon, radius, y, x] =
        for field <- String.split(row, ","), do: elem(Float.parse(field), 0)

      cap = SurfaceCap.disk(surface, lat, lon, radius)
      edge = Ellipsoid.to_cartesian(shape, y, x, 0)
      chord = Vector3.norm(Vector3.subtract(edge, cap.point))
      assert chord <= cap.ball + 1.0e-10
      assert chord > 0.995 * radius

      assert SurfaceCap.separation(cap.axis, SurfaceCap.scaled(surface, edge)) <=
               cap.angle + 1.0e-14
    end
  end
end
