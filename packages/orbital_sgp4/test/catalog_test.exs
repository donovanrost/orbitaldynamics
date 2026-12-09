defmodule Orbital.Sgp4.CatalogTest do
  use ExUnit.Case, async: true

  test "catalog mean elements initialize SGP4 directly" do
    {:ok, snapshot} = Orbital.OrbitData.Catalog.bundled()
    models = for %{orbit: {:sgp4, e}} <- Tuple.to_list(snapshot.entries), do: Orbital.Sgp4.init(e)
    assert length(models) == 2
    assert Enum.all?(models, &match?({:ok, %Orbital.Sgp4{}}, &1))
  end
end
