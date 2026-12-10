defmodule Orbital.Bench.RadioCatalogTest do
  use ExUnit.Case, async: true
  alias Orbital.Components
  alias Orbital.Components.{Catalog, Fidelity}
  alias Orbital.Link.DownlinkLinkBudget
  alias Orbital.Link.Transmission.Component
  alias Orbital.Campaign.Validation.Level5ContractFixtures

  test "a pinned radio binding closes a point budget at a declared clock rate" do
    dir = Application.app_dir(:orbital_link, "priv/examples/radio_catalog")

    files =
      Map.new(Path.wildcard(Path.join(dir, "*/*")), &{Path.relative_to(&1, dir), File.read!(&1)})

    assert {:ok, layer} =
             Catalog.layer(files, %{
               "id" => "radio",
               "namespaces" => ["radio"],
               "distribution" => "public"
             })

    assert {:ok, catalog} = Catalog.compose([layer])
    assert {:ok, _} = Fidelity.catalog(catalog, Component.fidelity_declarations())
    record = Catalog.record(catalog, "radio.modem", "1")
    binding = Catalog.binding(catalog, "radio.modem_binding", "1")
    assert {:ok, values} = Components.resolve(binding, record)
    doc = record["documents"]["modem"]

    mode =
      Component.mode(
        binding["model"]["variant"],
        values,
        record["id"],
        "#{doc["title"]}, #{doc["revision"]}, Table 1; sha256=#{doc["sha256"]}"
      )

    old = Level5ContractFixtures.downlink_link_budget_fixture()

    params =
      old
      |> Map.take(
        ~w(spacecraft_terminal ground_terminal rf_link access_window geometry margin_policy)
      )
      |> Map.merge(Map.take(old["provenance"], ~w(source source_revision)))
      |> Map.update!("margin_policy", &Map.delete(&1, "required_eb_n0"))
      |> Map.update!("rf_link", fn rf ->
        rf
        |> Map.drop(~w(occupied_bandwidth coding_efficiency modulation_efficiency))
        |> Map.merge(%{
          "allocated_bandwidth" => %{"unit" => "Hz", "value" => 1.25e6},
          "transmission" => mode
        })
      end)

    b = DownlinkLinkBudget.build(old["contact_binding"], params)
    assert :ok = DownlinkLinkBudget.validate_artifact(b)
    assert b["derived"]["supported_data_rate_bps"] == 950_000
  end
end
