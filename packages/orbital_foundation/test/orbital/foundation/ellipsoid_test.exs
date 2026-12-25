defmodule Orbital.Foundation.EllipsoidTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Ellipsoid, Vector3}
  @rad :math.pi() / 180

  test "independent rounded inputs through the deep interior and high orbit" do
    regions = JSON.decode!(File.read!("standard_suites/geodetic/grid.json"))
    assert length(regions) == 21

    for r <- regions do
      shape = Ellipsoid.new!(:sample, r["a_km"], r["f"])
      inputs = for h <- r["heights_km"], lat <- r["latitudes_deg"], do: {lat, h}
      assert length(r["rows"]) == length(inputs)

      for {{[xyz, [phi, lambda, height] | _], {lat, h}}, lon} <-
            Enum.zip(r["rows"], inputs) |> Enum.zip(Stream.cycle(r["longitudes_deg"])) do
        v = List.to_tuple(xyz)

        # The model report grades each band separately. Keep this package independent of the registry.
        limit = max(1.0e-10, abs(h) * 1.0e-15)

        assert Vector3.norm(Vector3.subtract(Ellipsoid.to_cartesian(shape, lat, lon, h), v)) <
                 limit

        {a, b, c} = Ellipsoid.from_cartesian(shape, v)

        assert_in_delta a * @rad,
                        phi,
                        if(r["shape"] == "flat" and r["band"] == "interior",
                          do: 3.0e-15,
                          else: 9.0e-16
                        )

        assert_in_delta :math.sin((b * @rad - lambda) / 2), 0, 1.0e-15
        assert_in_delta c, height, limit
      end
    end
  end

  test "both sides of the radius and flattening switches reconstruct the input" do
    for f <- [0.003359999, 0.00336, 0.003360001],
        r <- [899.999999, 900.0, 900.000001],
        angle <- 0..90 do
      shape = Ellipsoid.new!(:custom, 1000, f)
      v = {r * :math.cos(angle * @rad), 0.0, r * :math.sin(angle * @rad)}
      {lat, lon, h} = Ellipsoid.from_cartesian(shape, v)

      assert Vector3.norm(Vector3.subtract(Ellipsoid.to_cartesian(shape, lat, lon, h), v)) <
               2.0e-12
    end
  end

  test "the nearest equatorial-disc foot takes the northern tie" do
    shape = Ellipsoid.wgs84()
    {lat, lon, h} = Ellipsoid.from_cartesian(shape, {20, 0, 0})
    assert lat > 0 and abs(h) < shape.a_km - 20

    assert Vector3.norm(Vector3.subtract(Ellipsoid.to_cartesian(shape, lat, lon, h), {20, 0, 0})) <
             2.0e-12

    assert {90.0, axis_lon, _} = Ellipsoid.from_cartesian(shape, {0, 0, 12})
    assert axis_lon == 0.0
  end

  test "ERFA t_erfa_c published WGS84 and general ellipsoid cases" do
    cases = File.read!("standard_suites/erfa/cases.json") |> JSON.decode!()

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
