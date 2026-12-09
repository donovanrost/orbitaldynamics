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
    cases = File.read!("../orbital_fixtures/standard_suites/erfa/cases.json") |> JSON.decode!()

    for {direct, inverse} <- [{"gd2gc", "gc2gd"}, {"gd2gce", "gc2gde"}] do
      {shape, [lon, lat, height]} = shape(cases[direct]["inputs"])
      {^shape, [xyz]} = shape(cases[inverse]["inputs"])
      position = Ellipsoid.to_cartesian(shape, lat / @rad, lon / @rad, height / 1000)

      for {v, ref} <- Enum.zip(Tuple.to_list(position), cases[direct]["checks"]),
          do: assert_in_delta(v * 1000, ref["expected"], ref["tolerance"])

      [x, y, z] = xyz
      {lat, lon, h} = Ellipsoid.from_cartesian(shape, {x / 1000, y / 1000, z / 1000})

      for {v, ref} <- Enum.zip([lon * @rad, lat * @rad, h * 1000], cases[inverse]["checks"]),
          do: assert_in_delta(v, ref["expected"], ref["tolerance"])
    end
  end

  defp shape(["WGS84" | rest]), do: {Ellipsoid.wgs84(), rest}
  defp shape([a, f | rest]), do: {Ellipsoid.new!(:custom, a / 1000, f), rest}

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
