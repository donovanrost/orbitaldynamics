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
        frame <- [Frame.teme(), Frame.gcrf(), Frame.itrf()] do
      epochs = for t <- [-86400, 0, 3600, 3600, 600, -1], do: Epoch.add(e.epoch, t)
      opts = [frame: frame, policy: p]
      {:ok, grid} = Batch.grid(epochs, opts)
      assert {:ok, packed} = Batch.propagate_catalog(block, i..i, grid)

      case Sgp4.init(e) do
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
        V2.catalog(version, data, start, count, g.times, g.rotations)
      end
    end
  end
end
