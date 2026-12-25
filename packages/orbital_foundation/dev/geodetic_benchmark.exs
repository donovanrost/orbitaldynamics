# Run with mix run dev/geodetic_benchmark.exs from this package.
alias Orbital.Foundation.Ellipsoid

grid =
  for region <- JSON.decode!(File.read!("standard_suites/geodetic/grid.json")),
      {[[x, y, z] | _], i} <- Enum.with_index(region["rows"]) do
    shape = Ellipsoid.new!(:sample, region["a_km"], region["f"])
    latitudes = region["latitudes_deg"]
    longitudes = region["longitudes_deg"]

    {shape, Enum.at(latitudes, rem(i, length(latitudes))),
     Enum.at(longitudes, rem(i, length(longitudes))),
     Enum.at(region["heights_km"], div(i, length(latitudes))), {x, y, z}}
  end

earth =
  for h <- [0, 0.5, 100, 200, 400, 550, 800, 35786], lat <- -89..89//2 do
    lon = 1.9 * lat
    shape = Ellipsoid.wgs84()
    {shape, lat * 1.0, lon, h * 1.0, Ellipsoid.to_cartesian(shape, lat, lon, h)}
  end

for {label, rows} <- [earth: earth, grid: grid],
    {direction, fun} <- [
      forward: fn {s, lat, lon, h, _} -> Ellipsoid.to_cartesian(s, lat, lon, h) end,
      inverse: fn {s, _, _, _, xyz} -> Ellipsoid.from_cartesian(s, xyz) end
    ] do
  n = div(500_000, length(rows))

  run = fn ->
    for _ <- 1..n, reduce: :ok do
      :ok -> Enum.each(rows, fun)
    end
  end

  run.()
  ns = Enum.sort(for _ <- 1..11, do: elem(:timer.tc(run), 0) * 1000 / (n * length(rows)))

  IO.inspect({label, direction, Enum.map([2, 5, 8], &Float.round(Enum.at(ns, &1), 2))},
    label: "ns/call Q1 median Q3"
  )
end
