defmodule Orbital.Sgp4.CatalogTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.Catalog
  alias Orbital.Sgp4
  alias Orbital.Sgp4.Batch
  alias Orbital.Sgp4.Native.V2
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Astro.EarthOrientation.Parameters

  defp verification do
    members =
      Path.expand("../../orbital_orbit_data/test/fixtures/tle/SGP4-VER.TLE", __DIR__)
      |> File.stream!()
      |> Enum.filter(&String.starts_with?(&1, ["1 ", "2 "]))
      |> Enum.chunk_every(2)
      |> Enum.with_index(fn lines, i ->
        {"case-#{i}", IO.iodata_to_binary(lines),
         %{format: :tle, namespace: "CASE_#{i}", options: [checksum: :record, trailing: :keep]}}
      end)

    {:ok, s} = Catalog.ingest(members, source: "verification")
    assert Catalog.size(s) == length(members)
    s
  end

  test "packed verification rows match model grids byte for byte in each frame" do
    s = verification()
    block = Catalog.elements(s)
    {:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))

    for {%{orbit: {:sgp4, e}}, i} <- Enum.with_index(s),
        frame <- [Frame.teme(), Frame.gcrf(), Frame.itrf()],
        gravity <- [:wgs72, :wgs72old, :wgs84],
        mode <- [:improved, :afspc] do
      init = [gravity: gravity, mode: mode]
      epochs = for t <- [-86400, 0, 3600, 3600, 600, -1], do: Epoch.add(e.epoch, t)
      opts = [frame: frame, policy: p]
      {:ok, grid} = Batch.grid(epochs, opts)
      assert {:ok, packed} = Batch.propagate_catalog(block, i..i, grid, init)

      case Sgp4.init(e, init) do
        {:ok, m} ->
          assert {:ok, ^packed} = Batch.propagate([m], epochs, opts)
          assert {:ok, ^packed} = Batch.propagate([m], grid)

        {:error, error} ->
          code = if error.code == 254, do: 254, else: 253
          assert packed.status == :binary.copy(<<code>>, length(epochs))
      end
    end
  end

  test "negative fractional UTC and dense GCRF rotations match the prepared path" do
    s = verification()
    {:ok, i} = Catalog.row(s, {"CASE_3", "8195"})
    {:sgp4, e} = Catalog.entry(s, i).orbit
    epoch = Epoch.new!(-90_000_001, 999_999_999_999_999, :utc)
    e = %{e | epoch: epoch}
    {:ok, m} = Sgp4.init(e)
    {data, %{}} = Catalog.Elements.append(<<>>, {:sgp4, e})
    {:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
    epochs = for t <- 0..30, do: Epoch.add(epoch, t * 60)
    {:ok, g} = Batch.grid(epochs, frame: Frame.gcrf(), policy: p)
    assert {:ok, expected} = Batch.propagate([m], g)
    assert {:ok, ^expected} = Batch.propagate_catalog(%Catalog.Elements{data: data}, 0..0, g)
  end

  test "resonance and sample limits split both dimensions without changing row order" do
    s = verification()
    {:ok, i} = Catalog.row(s, {"CASE_3", "8195"})
    {:sgp4, e} = Catalog.entry(s, i).orbit
    {:ok, m} = Sgp4.init(e)
    block = Catalog.elements(s)
    row = binary_part(block.data, i * 96, 96)

    for {rows, minutes} <- [
          {2, List.duplicate([-2_000_000, 2_000_000], 8) |> List.flatten()},
          {1, 0..V2.sample_limit()},
          {div(V2.sample_limit(), 3) + 1, [720, 0, -720]}
        ] do
      {:ok, g} = Batch.grid(Enum.map(minutes, &Epoch.add(e.epoch, &1 * 60)))
      assert {:ok, expected} = Batch.propagate(List.duplicate(m, rows), g)

      assert {:ok, ^expected} =
               Batch.propagate_catalog(%{block | data: :binary.copy(row, rows)}, 0..(rows - 1), g)
    end
  end

  test "catalog initialization uses scalar option validation and isolates overflow" do
    {:ok, s} = Catalog.bundled()
    %{orbit: {:sgp4, e}} = entry = Catalog.entry(s, 0)
    {:ok, g} = Batch.grid([e.epoch])
    assert {:error, :invalid_batch} = Batch.propagate([], g, frame: Frame.teme())

    for opts <- [[gravity: :other], [mode: :other], [extra: true]] do
      assert {:error, _} = error = Sgp4.init(e, opts)
      assert Batch.propagate_catalog(Catalog.elements(s), 0..0, g, opts) == error
    end

    huge = Integer.pow(10, 399)
    members = [{entry.member, "", %{namespace: "SATCAT", format: :tle}}]

    for {field, status} <- [{:bstar, 253}, {:mean_motion_dot_over_2, 0}] do
      changed = Map.put(e, field, huge)
      first = %{entry | orbit: {:sgp4, changed}}

      store =
        Catalog.Store.new(members)
        |> Catalog.Store.append(first, 0, 0)
        |> Catalog.Store.append(entry, 0, 1)

      assert Catalog.Store.entry(store, 0) === first

      assert {:ok, %{status: <<^status, 0>>}} =
               Batch.propagate_catalog(%Catalog.Elements{data: store.data}, 0..1, g)

      if status == 253, do: assert({:error, %{reason: :invalid_elements}} = Sgp4.init(changed))
    end
  end

  test "mixed and malformed rows retain their positions and bad tile boundaries are rejected" do
    {:ok, s} = Catalog.bundled()
    block = Catalog.elements(s)
    {:ok, g} = Batch.grid([Catalog.Entry.epoch(Catalog.entry(s, 0))])
    <<prefix::binary-size(92), _, rest::binary>> = block.data
    bad = %{block | data: <<prefix::binary, 9, rest::binary>>}

    assert {:ok, %{status: <<253, 0, 252>>, states: states}} =
             Batch.propagate_catalog(bad, 0..2, g)

    nan = :binary.copy(<<0x7FF8000000000000::little-64>>, 6)
    assert binary_part(states, 0, 48) == nan and binary_part(states, 96, 48) == nan
    assert {:error, :invalid_batch} = Batch.propagate_catalog(block, 0..3, g)
    assert {:error, :invalid_batch} = Batch.propagate_catalog(block, 0..2//2, g)
    assert {:ok, %{shape: {0, 1, 6}}} = Batch.propagate_catalog(block, 0..-1//1, g)

    for {version, data, start, count} <- [
          {2, block.data, 0, 1},
          {1, <<0>>, 0, 1},
          {1, block.data, 3, 1},
          {1, block.data, 4, 0}
        ] do
      assert_raise ArgumentError, fn ->
        V2.catalog({version, 1, ?i}, data, start, count, g.times, g.rotations)
      end
    end
  end
end
