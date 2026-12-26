defmodule Orbital.Link.ClimatologyTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Link.Atmosphere.Climatology, as: Maps
  alias Maps.{Grid, Pack, Products, Reader, Statistics}

  defp parse(bytes, geometry, domain \\ :signed) do
    Reader.parse(bytes, %{
      name: "synthetic",
      grid: geometry,
      domain: domain,
      sha: Encoding.sha256_hex(bytes)
    })
  end

  defp grid(geometry, fun) do
    bytes =
      Enum.map_join(0..(geometry.rows - 1), "\n", fn i ->
        Enum.map_join(0..(geometry.cols - 1), " ", fn j -> to_string(fun.(i, j)) end)
      end)

    {:ok, g} = parse(bytes, geometry)
    g
  end

  defp constant(n), do: grid(Grid.new(3, 5, 90, 0, -90, 0, :float), fn _, _ -> n end)
  defp padded(fun), do: grid(Grid.new(5, 7, 90, 0, -90, 1, :float), fun)

  test "lossless signed decimals, scientific notation and located failures" do
    spec = Grid.new(2, 2, 0, 0, 1, 0, {16, 1000})
    {:ok, g} = parse(" -1.001  2.019\r\n3.002e+00\t0.0\n", spec)
    assert Grid.at(g, 0, 0) === -1.001
    assert Grid.at(g, 0, 1) === 2.019
    assert Grid.at(g, 1, 0) === 3.002
    assert byte_size(g.data) == 8

    for {text, row, col, error} <- [
          {"1 2", 2, 1, :row_count},
          {"1 2\n3", 2, 2, :column_count},
          {"1 2 3\n4 5", 1, 3, :column_count},
          {"1 2\n3 oops", 2, 2, :token},
          {"1 2\n3 -1", 2, 2, :domain},
          {"1 2\n0.0001 1", 2, 1, :precision},
          {"1 33\n3 4", 1, 2, :precision}
        ] do
      assert {:error, {"synthetic", ^row, ^col, ^error}} = parse(text, spec, :nonnegative)
    end

    assert {:error, {"file", :sha256}} =
             Reader.parse("1 2\n3 4", %{grid: spec, name: "file", domain: :positive, sha: "wrong"})
  end

  test "bilinear functions, inclusive seams, longitude conventions and both poles" do
    f = fn i, j -> 2 * i * j + 3 * i + 4 * j + 5 end

    for west <- [-180, 0] do
      g = grid(Grid.new(3, 5, -90, west, 90, 0, :float), f)
      assert Grid.bilinear(g, -45, west + 135) == f.(0.5, 1.5)
      assert Grid.bilinear(g, -90, west + 360) == f.(0, 0)
      assert Grid.bilinear(g, 90, west) == f.(2, 0)
      assert Grid.bilinear(g, 10, -180) == Grid.bilinear(g, 10, 180)
      assert Grid.bilinear(g, 10, 0) == Grid.bilinear(g, 10, 360)
      assert Grid.bilinear(g, 0, west - 45) == f.(1, 3.5)
    end
  end

  test "bicubic reproduces quadratics and uses reflected padding at polar half cells" do
    f = fn i, j -> i * i + 2 * j * j + i * j end
    assert Grid.bicubic(padded(f), 45, 135) == f.(1.5, 2.5)
    assert Grid.bicubic(padded(f), -90, 0) == f.(3, 1)
    # Cell-centred samples reflected across each pole with a half-turn.
    g =
      grid(Grid.new(6, 8, 90, -180, -90, 1.5, :float), fn i, j ->
        shift = if i in 2..3, do: 0, else: 2
        Integer.mod(j + shift, 4)
      end)

    for lat <- [-90, 90] do
      assert Grid.bicubic(g, lat, -180) == Grid.bicubic(g, lat, 180)
      assert Grid.bicubic(g, lat, -135) == 1.0
    end
  end

  test "exact levels need no neighbours, interior probabilities interpolate in log p" do
    g = %{{:cloud, 5} => constant(1), {:cloud, 10} => constant(3)}
    assert Statistics.cloud(g, 0, 0, 5.0) == 1
    assert_in_delta Statistics.cloud(g, 0, 0, :math.sqrt(50)), 2, 1.0e-14
    assert catch_throw(Statistics.cloud(g, 0, 0, 11)) == {:missing_grid, {:cloud, 20}}
    assert catch_throw(Statistics.cloud(g, 0, 0, 0)) == {:probability_out_of_range, :cloud, 0}
  end

  defp gas_grids do
    fixed = %{z: constant(0), ps: constant(8), ts: constant(-6), vs: constant(2)}

    for p <- [:mean, 5],
        {key, v} <- [pressure: 1000, temperature: 290, rho: 10, column: 20],
        into: fixed do
      {{key, p}, constant(if p == :mean, do: v, else: v + 1)}
    end
  end

  test "P.2145 adjusts each corner before blending, with linear temperature lapse" do
    z = grid(constant(0), fn _, j -> j end)
    {{p, t, r, v}, _} = Statistics.gas(%{gas_grids() | z: z}, 45, 45, 1, 5)
    assert_in_delta p, 500 * (:math.exp(-1 / 8) + 1), 1.0e-12
    assert t == 287
    assert_in_delta r, 5 * (:math.exp(-0.5) + 1), 1.0e-12
    assert v == 2 * r
  end

  test "P.836 interpolates its own terrain at each corner and uses each level's VSCH" do
    g = %{topo: padded(fn _, j -> j - 1 end)}

    g =
      for {p, s} <- [{5, 1}, {10, 2}],
          {key, v} <- [scale: s, density: 4, water: 8],
          into: g,
          do: {{key, p}, constant(v)}

    {r, v} = Statistics.vapour(g, 45, 45, 1, :math.sqrt(50))
    assert_in_delta r, 2 + :math.exp(-1) + :math.exp(-0.5), 1.0e-12
    assert v == 2 * r
  end

  test "cloud threshold ignores zero-weight neighbours at a node" do
    pl = grid(constant(0), fn _, j -> if j == 0, do: 5, else: 0.02 end)
    g = %{pl: pl, ml: constant(-2), sl: constant(1)}
    refute Statistics.lognormal(g, 90, 0).zero_attenuation
    assert %{zero_attenuation: true, ml: nil, sl: nil} = Statistics.lognormal(g, 45, 45)

    assert {:error, {"synthetic", 1, 2, :domain}} =
             parse("NaN -32.000", Grid.new(1, 2, 0, 0, 1, 0, {16, 1000}), :lognormal)
  end

  test "source attribution, stable request identity, height datums and probability floor" do
    g =
      Map.merge(gas_grids(), %{
        {:cloud, 5} => constant(0.3),
        rain: constant(25),
        isotherm: constant(4),
        wet: constant(70),
        terrain: padded(fn _, _ -> 100 end),
        geoid: padded(fn _, _ -> 20 end)
      })

    pack = %Pack{grids: g, ref: "synthetic"}
    loc = %{latitude_deg: 45, longitude_deg: -90}

    assert [{:ok, a}, {:ok, b}, {:error, :invalid_location}] =
             Maps.sites(pack, [loc, %{loc | longitude_deg: 270}, %{}], 1)

    assert a.dataset == b.dataset
    assert {:ok, _} = Dataset.from_map(Dataset.to_map(a.dataset))
    assert a.dataset.provenance["fields"]["mean_vapour_g_m3"] == "P.2145-0"
    assert a.cloud_percent == 5 and a.gas_percent == 5
    assert_in_delta a.height_difference, 4.26, 1.0e-12

    {:ok, c} =
      Maps.site(pack, Map.put(loc, :ellipsoid_km, 0.12), 1,
        gas_route: "mean",
        sky_surface_temperature_k: 280
      )

    assert c.height_difference == a.height_difference
    assert c.mean == c.surface
    assert c.dataset.sha256 != a.dataset.sha256
    assert c.tmr == 37.34 + 0.81 * 280

    assert {:error, :invalid_height} =
             Maps.site(pack, Map.merge(loc, %{msl_km: 0, ellipsoid_km: 1}), 1)

    assert {:error, :probability_out_of_range} = Maps.site(pack, loc, 51)
    assert {:error, {:missing_grid, :wet}} = Maps.lookup(%Pack{grids: %{}}, loc, :wet)
  end

  test "missing cells only invalidate contributing corners" do
    g = gas_grids()
    t = grid(constant(0), fn _, j -> if j == 0, do: 280, else: 0 end)
    g = Map.put(g, {:temperature, 5}, t)
    assert {_, {_, 280.0, _, _}} = Statistics.gas(g, 90, 0, 0, 5)
    assert catch_throw(Statistics.gas(g, 90, 45, 0, 5)) == {:missing_value, :temperature, 5, 1, 2}
    {:ok, bad} = parse("NaN 1 1 1 1\n1 1 1 1 1\n1 1 1 1 1", constant(1), :vapour)

    g = %{
      {:density, 5} => bad,
      {:scale, 5} => constant(2),
      {:water, 5} => constant(4),
      topo: padded(fn _, _ -> 0 end)
    }

    assert catch_throw(Statistics.vapour(g, 90, 0, 0, 5)) == {:missing_value, :vapour, 5, 1, 1}
    assert Statistics.vapour(g, 90, 90, 0, 5) == {1.0, 4.0}
  end

  test "pinned product selection and cache integrity" do
    assert {:error, :invalid_selection} = Maps.prepare(".", products: [:unknown])
    assert {:error, :invalid_cache} = Maps.load("bad")
    assert length(Products.specs(Map.keys(Maps.editions()), :all)) == 182
  end
end
