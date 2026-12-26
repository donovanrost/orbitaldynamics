defmodule Orbital.Link.Atmosphere.Climatology.Products do
  @moduledoc false
  alias Orbital.Link.Atmosphere.Climatology.Grid

  @external_resource Path.join(__DIR__, "sha256.txt")
  @pins File.stream!(@external_resource)
        |> Map.new(fn line ->
          [sha, name] = String.split(line)
          {name, sha}
        end)
  @annual [
    0.01,
    0.02,
    0.03,
    0.05,
    0.1,
    0.2,
    0.3,
    0.5,
    1,
    2,
    3,
    5,
    10,
    20,
    30,
    50,
    60,
    70,
    80,
    90,
    95,
    99
  ]
  @default [:rain, :isotherm, :wet, :terrain, :geoid, :cloud, :gas]
  @editions %{
    rain: "P.837-8",
    isotherm: "P.839-4",
    wet: "P.453-14",
    terrain: "P.1511-3",
    geoid: "P.1511-3",
    cloud: "P.840-9",
    gas: "P.2145-0",
    vapour: "P.836-6",
    lognormal: "P.840-9"
  }
  def editions, do: @editions
  def default, do: @default
  def probabilities(:cloud), do: @annual ++ [100]
  def probabilities(:gas), do: @annual
  def probabilities(:vapour), do: Enum.drop(@annual, 4)
  def probabilities(_), do: []

  def specs(products, range) do
    for product <- Enum.sort(products), {key, name, geometry, domain} <- files(product, range) do
      %{
        product: product,
        key: key,
        name: name,
        grid: geometry,
        domain: domain,
        sha: Map.fetch!(@pins, name)
      }
    end
  end

  defp files(:rain, _),
    do: [{:rain, "R001.TXT", Grid.new(1441, 2881, -90, -180, 0.125, 0, {32, 1000}), :nonnegative}]

  defp files(:isotherm, _),
    do: [{:isotherm, "h0.txt", Grid.new(121, 241, 90, 0, -1.5, 0, {16, 1000}), :nonnegative}]

  defp files(:wet, _),
    do: [
      {:wet, "NWET_Annual_50.TXT", Grid.new(241, 481, -90, -180, 0.75, 0, {32, 1000}),
       :nonnegative}
    ]

  defp files(:terrain, _),
    do: [{:terrain, "TOPO.dat", Grid.new(2164, 4324, 90, -180, -1 / 12, 1.5, {16, 1}), :signed}]

  defp files(:geoid, _),
    do: [{:geoid, "EGM2008.txt", Grid.new(2165, 4325, 90, -180, -1 / 12, 2, {16, 10}), :signed}]

  defp files(:lognormal, _),
    do: [
      {:ml, "mL.TXT", quarter(16), :lognormal},
      {:sl, "sL.TXT", quarter(16), :lognormal},
      {:pl, "PL.TXT", quarter(32), :percent}
    ]

  defp files(:cloud, range) do
    for p <- levels(:cloud, range),
        do: {{:cloud, p}, "L_#{suffix(p)}.TXT", quarter(16), :nonnegative}
  end

  defp files(:gas, range) do
    fixed = [
      {:z, "Z_ground.TXT", quarter(32, 1_000_000), :signed},
      {:ps, "PSCH.TXT", quarter(16), :positive},
      {:ts, "TSCH.TXT", quarter(16), :signed},
      {:vs, "VSCH.TXT", quarter(16), :positive}
    ]

    layers =
      for p <- [:mean | levels(:gas, range)],
          {key, label} <- [pressure: "P", temperature: "T", rho: "RHO", column: "V"] do
        {{key, p}, "#{label}_#{suffix(p)}.TXT", quarter(32),
         if(key == :pressure, do: :positive, else: :nonnegative)}
      end

    fixed ++ layers
  end

  defp files(:vapour, _) do
    layers =
      for p <- probabilities(:vapour),
          {key, label} <- [density: "RHO", water: "V", scale: "VSCH"] do
        {{key, p}, "#{label}_#{suffix(p)}_v4.txt", Grid.new(161, 321, 90, 0, -1.125, 0, :float),
         :vapour}
      end

    [{:topo, "TOPO_0DOT5.txt", Grid.new(363, 723, 90, 0, -0.5, 1, {32, 10000}), :signed} | layers]
  end

  defp levels(product, :all), do: probabilities(product)
  defp levels(_, :site), do: [5, 10, 20, 30, 50]
  defp quarter(bits, scale \\ 1000), do: Grid.new(721, 1441, -90, -180, 0.25, 0, {bits, scale})
  defp suffix(p), do: String.replace(to_string(p), ".", "")
end
