defmodule Orbital.Sgp4.GpCatalogTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.{Catalog, Tle}
  alias Orbital.Sgp4
  @fixtures Path.expand("../../orbital_orbit_data/test/fixtures", __DIR__)

  test "all GP encodings reproduce the Vallado near-Earth and deep-space TLE grids" do
    catalogs =
      for ext <- ~w(kvn xml json) do
        d =
          if ext == "json",
            do: %{format: :gp_json},
            else: %{format: :omm, options: [profile: :gp_producer]}

        bytes = File.read!(Path.join(@fixtures, "gp/verification." <> ext))

        {:ok, s} =
          Catalog.ingest([{"gp", bytes, Map.put(d, :namespace, "SATCAT")}],
            source: "verification"
          )

        s
      end

    source = File.read!(Path.join(@fixtures, "tle/SGP4-VER.TLE"))
    records = Tle.decode_many(source, checksum: :record, trailing: :keep)

    for {id, grid} <- [{5, 0..4320//360}, {28057, 0..2880//120}, {28129, 0..1440//120}] do
      {:ok, r} =
        Enum.find(records, fn
          {:ok, r} -> r.elements.catalog_number == id
          _ -> false
        end)

      {:ok, baseline} = Sgp4.init(r.elements)

      for s <- catalogs do
        {:ok, %{orbit: {:sgp4, e}}} = Catalog.fetch(s, {"SATCAT", id})
        assert %{e | object_name: nil} === r.elements
        {:ok, model} = Sgp4.init(e)

        for minutes <- grid do
          assert {:ok, state} = Sgp4.propagate(baseline, minutes)
          assert {:ok, ^state} = Sgp4.propagate(model, minutes)
        end
      end
    end
  end
end
