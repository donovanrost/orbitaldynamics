defmodule Orbital.Foundation.EllipsoidTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Ellipsoid, Vector3}
  @rad :math.pi() / 180

  test "ERFA forward-generated coordinates, below sea level through high orbit" do
    shape = Ellipsoid.wgs84()

    for row <- File.stream!("test/fixtures/geodetic.csv") |> Stream.drop(1) do
      [lat, lon, h, x, y, z, erfa_lat] =
        for s <- String.split(String.trim(row), ","), do: elem(Float.parse(s), 0)

      xyz = Ellipsoid.to_cartesian(shape, lat, lon, h)
      assert Vector3.norm(Vector3.subtract(xyz, {x, y, z})) < 1.0e-9

      for v <- [xyz, {x, y, z}] do
        {phi, lambda, height} = Ellipsoid.from_cartesian(shape, v)
        assert abs(phi - lat) * @rad < 1.0e-12
        assert abs(phi - erfa_lat) * @rad < 5.0e-11
        assert abs(lambda - lon) * @rad < 1.0e-12
        assert_in_delta height, h, 1.0e-9
      end
    end
  end

  test "ERFA t_erfa_c published WGS84 and general ellipsoid cases" do
    for {shape, x, y, z, phi, h} <- [
          {Ellipsoid.wgs84(), -5_599_000.5577049947, 233_011.67223479203, -3_040_909.4706983363,
           0.97160184819075459, 331.4172461426059892},
          {Ellipsoid.new!(:custom, 6378.136, 0.0033528), -5_598_999.6665116328,
           233_011.6351463057189, -3_040_909.0517314132, 0.9716018377570411532,
           332.36862495764397}
        ] do
      {a, b, c} = Ellipsoid.to_cartesian(shape, -0.5 / @rad, 3.1 / @rad, 2.5)
      for {got, want} <- [{a, x}, {b, y}, {c, z}], do: assert_in_delta(got * 1000, want, 1.0e-7)
      {lat, lon, height} = Ellipsoid.from_cartesian(shape, {2000, 3000, 5244})
      assert_in_delta lat * @rad, phi, 1.0e-14
      assert_in_delta lon * @rad, 0.9827937232473290680, 1.0e-14
      assert_in_delta height * 1000, h, 1.0e-8
    end
  end

  test "polar axis, center and gradient normal" do
    shape = Ellipsoid.wgs84()
    b = shape.a_km * (1 - shape.f)
    assert Ellipsoid.from_cartesian(shape, {0, 0, -b}) == {-90.0, 0.0, 0.0}
    assert_raise ArgumentError, fn -> Ellipsoid.from_cartesian(shape, {0, 0, 0}) end
    {x, y, z} = Ellipsoid.to_cartesian(shape, 45, 73, 0)
    gradient = {x / shape.a_km / shape.a_km, y / shape.a_km / shape.a_km, z / b / b}
    normal = Ellipsoid.normal(45, 73)

    assert Vector3.norm(
             Vector3.cross(normal, Vector3.scale(gradient, 1 / Vector3.norm(gradient)))
           ) < 1.0e-14

    assert_in_delta 45 - :math.atan2(z, :math.sqrt(x * x + y * y)) / @rad, 0.19242, 0.00001
  end
end
