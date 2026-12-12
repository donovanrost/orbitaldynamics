# Run from orbital_sgp4 with mix run ../orbital_bench/dev/benchmark_sgp4.exs TEME|GCRF|ITRF.
# Element shapes repeat over a synthetic current catalog at a common epoch.
alias Orbital.Sgp4
alias Orbital.OrbitData.Tle
alias Orbital.Foundation.{Epoch, Frame}
alias Orbital.Astro.EarthOrientation.Parameters

[output | options] = System.argv()

repeats =
  case options do
    [] ->
      5

    [n] ->
      count = String.to_integer(n)
      true = count > 0
      count
  end

measure = fn run ->
  times = for _ <- 1..repeats, do: elem(:timer.tc(run), 0)
  sorted = Enum.sort(times)
  {Enum.at(sorted, div(length(sorted), 2)), hd(sorted), List.last(sorted)}
end

target =
  %{"TEME" => Frame.teme(), "GCRF" => Frame.gcrf(), "ITRF" => Frame.itrf()} |> Map.fetch!(output)

records =
  Path.expand("../../orbital_orbit_data/test/fixtures/tle/SGP4-VER.TLE", __DIR__)
  |> File.read!()
  |> Tle.decode_many(checksum: :record, trailing: :keep)

epoch = Epoch.new!(200_000_000, :utc)

models =
  for index <- [0, 0, 0, 0, 0, 0, 0, 1, 3, 24] do
    {:ok, rec} = Enum.at(records, index)
    elements = %{rec.elements | epoch: epoch}
    {:ok, model} = Sgp4.init(elements)
    model
  end

epochs = for i <- 0..1439, do: Epoch.shift(epoch, i * 60)

{:ok, policy} =
  Parameters.new(%{
    ut1_utc_s: 0.317,
    xp_arcsec: 0.15,
    yp_arcsec: -0.27,
    dx_mas: 0.22,
    dy_mas: -0.14,
    lod_s: 0.0013
  })

for model <- Enum.uniq_by(models, & &1.elements.catalog_number) do
  for {name, call} <- [
        {:init, fn -> Sgp4.init(model.elements) end},
        {:offset_day, fn -> Sgp4.propagate(model, 1440) end},
        {:offset_ten_days, fn -> Sgp4.propagate(model, 14400) end},
        {:extreme, fn -> Sgp4.propagate(model, 2_000_000) end},
        {:state, fn -> Sgp4.state_at(model, List.first(epochs)) end}
      ] do
    count = if name == :extreme, do: 100, else: 5000

    {median, low, high} =
      measure.(fn ->
        Enum.each(1..count, fn _ ->
          case call.() do
            {:ok, _} -> :ok
            {:error, %Sgp4.Error{}} when name == :extreme -> :ok
          end
        end)
      end)

    IO.inspect({model.elements.catalog_number, name, median / count, low / count, high / count},
      label: "microseconds per call"
    )
  end
end

tile_size = 200
# A distinct immutable resource per object, as in an initialized catalog.
catalog =
  for i <- 0..29_999 do
    base = Enum.at(models, rem(i, length(models)))
    {:ok, model} = Sgp4.init(%{base.elements | catalog_number: i})
    model
  end

{us, low, high} =
  measure.(fn ->
    count =
      catalog
      |> Enum.chunk_every(tile_size)
      |> Task.async_stream(
        fn tile ->
          {:ok, %{states: states, status: statuses}} =
            Sgp4.Batch.propagate(tile, epochs, frame: target, policy: policy)

          true = statuses == :binary.copy(<<0>>, length(tile) * length(epochs))
          div(byte_size(states), 48)
        end,
        max_concurrency: System.schedulers_online(),
        timeout: :infinity,
        ordered: false
      )
      |> Enum.reduce(0, fn {:ok, n}, acc -> acc + n end)

    true = count == 43_200_000
  end)

count = 43_200_000

IO.inspect(
  %{
    target: output,
    states: count,
    throughput: count * 1.0e6 / us,
    wall_range_s: {low / 1.0e6, high / 1.0e6},
    wall_s: us / 1.0e6,
    schedulers: System.schedulers_online(),
    dirty_cpu: :erlang.system_info(:dirty_cpu_schedulers_online),
    build: Sgp4.build_info()
  },
  label: "catalog benchmark"
)
