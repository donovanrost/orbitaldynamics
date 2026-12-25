defmodule Orbital.Astro.Environment.GeodeticSamples do
  @moduledoc "Discrete geodetic grid and absolute error budgets by length scale."
  @shapes [
    {"sphere", 6371.0, 0.0},
    {"wgs84", 6378.137, 1 / 298.257223563},
    {"grs80", 6378.137, 1 / 298.257222101},
    {"wgs72", 6378.135, 1 / 298.26},
    {"custom", 6378.136, 0.0033528},
    {"oblate", 71492.0, 0.0649},
    {"flat", 6378.137, 0.3}
  ]
  @positive [1.0e-12, 1.0e-6, 15, 30, 45, 60, 75, 89.9, 89.999999, 89.999999999, 90]
  @latitudes Enum.reverse(Enum.map(@positive, &(-&1))) ++ [0 | @positive]
  @longitudes [-180, -179.999999, -73.25, 0, 37, 179.999999, 180]
  @bands ~w(interior orbit distant)
  def source_ids, do: for({name, _, _} <- @shapes, band <- @bands, do: "geodetic.#{name}.#{band}")

  def record do
    %{
      "id" => "geometry.geodetic_conversion",
      "model" => "ellipsoid_geodetic_conversion",
      "implementation" => "ellipsoid",
      "validation_level" => "validated",
      "datasets" => [
        %{
          "ref" =>
            "standard_suite.geodetic@sha256:796450575da0c9bb0b335d445443e61432b15c24368a2037a0a24c73c95b5254",
          "version" => "1"
        },
        %{
          "ref" =>
            "standard_suite.erfa@sha256:37b728cb3ebdde65fe142ee8e86172bb97faf4f0c2bdb3f189dc460d62372eb5",
          "version" => "1"
        }
      ],
      "covered_regime" =>
        "Seven sampled ellipsoids. Each region is ordered by height, then latitude. Row i uses longitudes_deg[i mod 7], starting at i = 0.",
      "evidence" => [
        "ERFA routine vectors, PyERFA forward coordinates and a 60-digit independent grid with inverses of rounded inputs."
      ],
      "known_limits" => [
        "Only the listed samples are covered. No claim at or below h = −a(1−f)². The centre is undefined and longitude is omitted on the axis."
      ],
      "tolerances" => %{"max_latitude_rad" => 3.0e-15, "longitude_rad" => 2.0e-15},
      "scope" => %{
        "regions" =>
          for {name, a, f} <- @shapes, band <- @bands do
            id = "#{name}.#{band}"
            source = "geodetic." <> id

            %{
              "id" => id,
              "parameters" => %{
                "shape" => name,
                "a_km" => a,
                "f" => f,
                "band" => band,
                "heights_km" => heights(band, a, f),
                "latitudes_deg" => @latitudes,
                "longitudes_deg" => @longitudes
              },
              "tolerances" => limits(name, band),
              "evidence" => [%{"source" => source, "case" => source}]
            }
          end
      }
    }
  end

  defp heights("interior", a, f) do
    limit = a * ((1 - f) * (1 - f))
    [-0.99 * limit, if(f == 0.3, do: -0.97 * limit, else: -6200), -1000]
  end

  defp heights("orbit", _, _), do: [-100, -1, 0, 1, 100, 500, 2000, 20000, 35786]
  defp heights("distant", _, _), do: [384_400, 100_000_000]

  def limits(name, band) do
    {height, xyz} =
      case {name, band} do
        {_, "distant"} -> {6.0e-8, 8.0e-8}
        {"oblate", "interior"} -> {5.0e-11, 6.0e-11}
        {"oblate", "orbit"} -> {9.0e-11, 8.0e-11}
        {_, "interior"} -> {4.0e-12, 4.0e-12}
        {_, "orbit"} -> {2.0e-11, 3.0e-11}
      end

    limits = %{
      "grid.*.latitude_rad" =>
        if({name, band} == {"flat", "interior"}, do: 3.0e-15, else: 9.0e-16),
      "grid.*.longitude_rad" => 2.0e-15,
      "grid.*.height_km" => height,
      "grid.*.cartesian_km" => xyz
    }

    case {name, band} do
      {"wgs72", "distant"} -> Map.put(limits, "grid.*.pyerfa_km", 6.0e-8)
      {id, _} when id in ~w(wgs84 grs80 wgs72) -> Map.put(limits, "grid.*.pyerfa_km", xyz)
      _ -> limits
    end
  end
end
