# ERL_FLAGS='+S 2' /usr/bin/time -l mix run dev/oem_bench.exs mixed  (or oem, maneuver)
Code.require_file("catalog_source.exs", __DIR__)
Code.require_file("oem_source.exs", __DIR__)
alias Orbital.OrbitData.Catalog
alias Orbital.Sgp4.Batch
alias Orbital.Foundation.{Epoch, Frame}

[mode] = System.argv()

gp =
  case mode do
    "mixed" -> CatalogSource.members(30000)
    mode when mode in ["oem", "maneuver"] -> []
  end

split = mode == "maneuver"
sources = {OemSource.source("HERMITE", 7, split), OemSource.source("LAGRANGE", 7, split)}

members =
  for i <- 1..1000 do
    {"oem-#{i}", elem(sources, rem(i, 2)), %{format: :oem, primary: {"OWNER", to_string(i)}}}
  end

{us, {:ok, s}} = :timer.tc(fn -> Catalog.ingest(gp ++ members, source: "synthetic") end)
IO.inspect(us, label: "ingest us")
epochs = for i <- 0..1439, do: Epoch.add(OemSource.origin(), 60 * i + 30)

{:ok, p} =
  Orbital.Astro.EarthOrientation.Parameters.new(
    Map.new(Orbital.Astro.EarthOrientation.Parameters.fields(), &{&1, 0.0})
  )

block = Catalog.elements(s)
n = s.count
ranges = for i <- 0..(n - 1)//200, do: i..(i + 199)
slice = fn -> Enum.map(ranges, &Catalog.Elements.slice(block, &1)) end

send_views = fn views ->
  views
  |> Task.async_stream(fn view -> map_size(view.ephemerides) end, ordered: false)
  |> Enum.each(fn {:ok, _} -> :ok end)
end

median = fn f ->
  f.()
  for(_ <- 1..5, do: elem(:timer.tc(f), 0)) |> Enum.sort() |> Enum.at(2)
end

tiles = slice.()

IO.inspect(%{
  slice_us: median.(slice),
  sliced_tasks_us: median.(fn -> send_views.(tiles) end),
  full_view_tasks_us: median.(fn -> send_views.(List.duplicate(block, length(tiles))) end)
})

run = fn ->
  {:ok, g} = Batch.grid(epochs, frame: Frame.gcrf(), policy: p, catalog: block)

  ranges
  |> Stream.map(&Catalog.Elements.slice(block, &1))
  |> Task.async_stream(
    fn view ->
      {:ok, tile} = Batch.propagate_catalog(view, 0..199, g)
      true = tile.status == :binary.copy(<<0>>, 200 * 1440)
    end,
    timeout: :infinity,
    ordered: false
  )
  |> Enum.each(fn {:ok, true} -> :ok end)
end

wall = median.(run)
IO.inspect(%{rows: n, wall_us: wall, states_per_second: n * 1.44e9 / wall})

if split do
  grid = fn -> Batch.grid(epochs, frame: Frame.gcrf(), policy: p, catalog: block) end
  # Shift the query day beyond the source spans for a grid-only control
  # with the same number of epochs, source frames and metadata lookups.
  outside = Enum.map(epochs, &Epoch.add(&1, 4 * 86400))
  control = fn -> Batch.grid(outside, frame: Frame.gcrf(), policy: p, catalog: block) end
  {:ok, g} = grid.()
  {_, ends} = g.sources[Frame.teme()]

  dispatch = fn rotations ->
    tiles |> Task.async_stream(fn _ -> map_size(rotations) end) |> Stream.run()
  end

  totals =
    for view <- tiles, reduce: {0, 0, 0} do
      {count, pieces, bytes} ->
        {:ok, t} = Batch.propagate_catalog(view, 0..199, g)
        records = List.flatten(Map.values(t.breaks))

        {count + length(records), pieces + Enum.sum(for {_, true, ps} <- records, do: length(ps)),
         bytes + :erlang.external_size(t.breaks)}
    end

  IO.inspect(%{
    records_pieces_external_bytes: totals,
    distinct_ends: map_size(ends),
    grid_us: median.(grid),
    grid_without_ends_us: median.(control),
    dispatch_us: median.(fn -> dispatch.(ends) end),
    empty_dispatch_us: median.(fn -> dispatch.(%{}) end)
  })
end
