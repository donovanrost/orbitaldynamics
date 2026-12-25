defmodule Orbital.Evidence.ModelReport.Geodetic do
  @moduledoc "Forward position and inverse normal residuals for the offline grid."
  alias Orbital.Astro.Environment.GeodeticSamples
  alias Orbital.Evidence.{StandardSuite, ModelReport.SuiteSource}
  alias Orbital.Foundation.{Ellipsoid, Vector3}
  @rad :math.pi() / 180

  def sources do
    suite = StandardSuite.load!("geodetic")

    for region <- JSON.decode!(suite.members["grid.json"]) do
      %{"shape" => name, "band" => band, "rows" => rows} = region

      shape =
        if name == "wgs84",
          do: Ellipsoid.wgs84(),
          else: Ellipsoid.new!(:sample, region["a_km"], region["f"])

      limits = GeodeticSamples.limits(name, band)
      inputs = for h <- region["heights_km"], lat <- region["latitudes_deg"], do: {lat, h}
      true = length(rows) == length(inputs)

      checks =
        Enum.zip([rows, inputs, Stream.cycle(region["longitudes_deg"])])
        |> Enum.with_index()
        |> Enum.flat_map(fn {{row, {lat, h}, lon}, i} ->
          check(shape, lat, lon, h, row, i, limits)
        end)

      id = "geodetic.#{name}.#{band}"

      SuiteSource.scoped(
        id,
        "geometry.geodetic_conversion",
        "#{name} #{band} grid",
        checks,
        suite,
        Map.delete(region, "rows")
      )
    end
  end

  defp check(shape, lat, lon, h, [xyz, [phi, lambda, height] | erfa], i, limits) do
    actual = Ellipsoid.to_cartesian(shape, lat, lon, h)
    {a, b, c} = Ellipsoid.from_cartesian(shape, List.to_tuple(xyz))
    delta = abs(b * @rad - lambda)

    residuals = [
      {"latitude_rad", abs(a * @rad - phi)},
      {"height_km", abs(c - height)},
      {"cartesian_km", distance(actual, xyz)}
    ]

    longitude =
      if abs(lat) == 90, do: [], else: [{"longitude_rad", min(delta, 2 * :math.pi() - delta)}]

    forward = for ref <- erfa, do: {"pyerfa_km", distance(actual, ref)}

    for {name, value} <- residuals ++ longitude ++ forward do
      SuiteSource.check("grid.#{i}.#{name}", value, 0.0, Map.fetch!(limits, "grid.*." <> name))
    end
  end

  defp distance(actual, xyz), do: Vector3.norm(Vector3.subtract(actual, List.to_tuple(xyz)))
end
