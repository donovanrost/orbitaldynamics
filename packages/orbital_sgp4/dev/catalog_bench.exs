# ERL_FLAGS='+S 2' mix run dev/catalog_bench.exs 30000  # or 500000
Code.require_file("catalog_source.exs", __DIR__)
alias Orbital.OrbitData.Catalog
alias Orbital.Sgp4
alias Orbital.Sgp4.Batch
alias Orbital.Foundation.{Epoch, Frame}
[n] = System.argv()
n = String.to_integer(n)
true = n in [30000, 500_000]
members = CatalogSource.members(n)
{:ok, s} = Catalog.ingest(members, source: "synthetic")
epoch = Catalog.Entry.epoch(Catalog.entry(s, 0))
epochs = for i <- 0..if(n == 30000, do: 1439, else: 0), do: Epoch.add(epoch, 60 * i)

{:ok, p} =
  Orbital.Astro.EarthOrientation.Parameters.new(%{
    ut1_utc_s: 0.317,
    xp_arcsec: 0.15,
    yp_arcsec: -0.27,
    dx_mas: 0.22,
    dy_mas: -0.14,
    lod_s: 0.0013
  })

opts = [frame: Frame.gcrf(), policy: p]
tile = if n == 30000, do: 200, else: 10000

run = fn ->
  elements = Catalog.elements(s)
  {:ok, grid} = Batch.grid(epochs, opts)

  0..(n - 1)//tile
  |> Task.async_stream(
    fn first ->
      {:ok, %{status: codes}} = Batch.propagate_catalog(elements, first..(first + tile - 1), grid)
      true = codes == :binary.copy(<<0>>, tile * length(epochs))
      byte_size(codes)
    end,
    timeout: :infinity,
    ordered: false
  )
  |> Enum.reduce(0, fn {:ok, num}, acc -> num + acc end)
end

IO.inspect(Sgp4.build_info().model_bytes * n, label: "equivalent prepared model bytes")

times =
  for _ <- 1..6 do
    :erlang.garbage_collect()
    {us, count} = :timer.tc(run)
    true = count == n * length(epochs)
    us
  end

median = Enum.at(Enum.sort(tl(times)), 2)

IO.inspect(%{
  objects: n,
  epochs: length(epochs),
  warm_us: tl(times),
  states_per_second: n * length(epochs) * 1.0e6 / median
})
