# ITU_MAPS=/path/to/maps mix run dev/climatology.exs [products]
# Run with /usr/bin/time -l for peak RSS on macOS. Run atmosphere.exs
# separately for the fixed-site prepare and evaluation benchmarks.
defmodule ClimatologyBench do
  alias Orbital.Link.Atmosphere.Climatology, as: Maps

  def run(dir, ["products"]) do
    for product <- Maps.default_products() ++ [:vapour, :lognormal] do
      pack = prepare(dir, [product])

      if product in [:vapour, :lognormal] do
        key = if product == :vapour, do: {:vapour, 7.5}, else: :lognormal
        point = %{latitude_deg: 51.5, longitude_deg: -0.14, msl_km: 0.03}
        measure(product, fn -> for _ <- 1..10_000, do: Maps.lookup(pack, point, key) end)
      end

      :erlang.garbage_collect()
    end
  end

  def run(dir, []) do
    pack = prepare(dir, Maps.default_products())
    {dump, bytes} = :timer.tc(fn -> Maps.dump(pack) end)
    {load, {:ok, copy}} = :timer.tc(fn -> Maps.load(bytes) end)
    true = copy.ref == pack.ref
    IO.inspect(%{cache_bytes: byte_size(bytes), dump_ms: dump / 1000, load_ms: load / 1000})
    :rand.seed(:exsss, {17, 31, 11})

    points =
      for _ <- 1..10_000,
          do: %{
            latitude_deg: :rand.uniform() * 180 - 90,
            longitude_deg: :rand.uniform() * 360 - 180
          }

    point = hd(points)
    measure(:single, fn -> for _ <- 1..10_000, do: Maps.site(pack, point, 7.5) end)
    measure(:batch, fn -> Maps.sites(pack, points, 7.5) end)

    measure(:concurrent, fn ->
      points
      |> Enum.chunk_every(500)
      |> Task.async_stream(&Maps.sites(pack, &1, 7.5))
      |> Enum.flat_map(fn {:ok, sites} -> sites end)
    end)
  end

  defp prepare(dir, products) do
    {us, {:ok, pack}} = :timer.tc(fn -> Maps.prepare(dir, products: products) end)

    IO.inspect(%{
      products: products,
      ms: us / 1000,
      bytes: Enum.sum_by(pack.grids, fn {_, g} -> byte_size(g.data) end)
    })

    pack
  end

  defp measure(name, fun) do
    times =
      for _ <- 1..5 do
        {us, results} = :timer.tc(fun)
        true = Enum.all?(results, &match?({:ok, _}, &1))
        us / length(results)
      end

    IO.inspect({name, :us_per_site, Enum.at(Enum.sort(times), 2)})
  end
end

ClimatologyBench.run(System.fetch_env!("ITU_MAPS"), System.argv())
