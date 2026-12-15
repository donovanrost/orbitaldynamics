defmodule Orbital.ComponentsTest do
  use ExUnit.Case, async: true
  import Orbital.Artifact.TestHelpers
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Components
  alias Orbital.Components.{Binding, Catalog, Record}

  setup_all do
    catalog = Catalog.load!()

    %{
      catalog: catalog,
      battery: catalog.records[{"example.battery", "1"}],
      wheel: catalog.records[{"example.reaction_wheel", "2"}],
      radio: catalog.records[{"example.transceiver", "1"}],
      binding: catalog.bindings[{"example.battery_binding", "1"}]
    }
  end

  test "all bundled records and bindings validate through the registry", %{catalog: c} do
    assert map_size(c.records) == 11
    Enum.each(Map.values(c.records) ++ Map.values(c.bindings), &assert_valid_artifact/1)

    for {_, record} <- c.records, {doc, meta} <- record["documents"] do
      assert meta["sha256"] ==
               Encoding.sha256_hex(
                 File.read!(
                   Application.app_dir(:orbital_components, "priv/catalog/documents/#{doc}.md")
                 )
               )
    end
  end

  test "collection identity covers the exact bytes of each member" do
    d = Catalog.dataset()
    root = Application.app_dir(:orbital_components, "priv/catalog")

    files =
      for path <- Path.wildcard(Path.join(root, "*/*")),
          into: %{},
          do: {Path.relative_to(path, root), File.read!(path)}

    meta = Map.take(Dataset.to_map(d), ~w(kind source provenance))
    assert length(d.members) == 45
    assert Dataset.collection!(meta, files) == d

    assert Dataset.collection!(meta, Map.update!(files, "records/battery.json", &(&1 <> " "))).sha256 !=
             d.sha256
  end

  test "strict decoding rejects duplicate document, fact and parameter keys and trailing data" do
    for key <- ~w(documents facts parameters) do
      assert_raise ArgumentError, ~r/duplicate JSON key/, fn ->
        Catalog.decode!(~s({"#{key}":{"a":1,"a":2}}))
      end
    end

    assert_raise ArgumentError, fn -> Catalog.decode!("{}{}") end
  end

  test "record rejects incomplete identity, invalid metadata and source claims", %{battery: r} do
    for bad <- [
          Map.delete(r, "id"),
          %{r | "id" => "local"},
          %{r | "kind" => "New kind"},
          %{r | "record_revision" => " "},
          put_in(r, ["part", "manufacturer"], false),
          %{r | "facts" => %{}},
          Map.delete(r, "curation"),
          put_in(r, ["curation", "transcribed_by"], ""),
          put_in(r, ["curation", "transcribed_on"], "2026-02-30"),
          put_in(r, ["documents", "battery_sheet", "issued_on"], "2026-13-01"),
          put_in(r, ["documents", "battery_sheet", "revision"], ""),
          put_in(r, ["documents", "battery_sheet", "sha256"], "ABC"),
          put_in(r, ["facts", "rated_charge", "source", "document"], "other"),
          put_in(r, ["facts", "rated_charge", "source", "locator"], %{}),
          put_in(r, ["facts", "rated_charge", "source", "locator"], %{"page" => :null}),
          put_in(r, ["facts", "nominal_energy", "source", "method"], " "),
          put_in(r, ["facts", "nominal_energy", "source", "inputs"], []),
          put_in(r, ["facts", "nominal_energy", "source", "inputs"], ["unknown"]),
          put_in(r, ["facts", "rated_charge", "source"], %{
            "transcription" => "derived",
            "inputs" => ["nominal_energy"],
            "method" => "Inferred"
          }),
          put_in(r, ["facts", "rated_charge", "source"], %{
            "transcription" => "assumed",
            "basis" => " "
          })
        ],
        do: assert(Record.issues(bad) != [], inspect(bad))

    assert [] == Record.issues(%{r | "kind" => "new_instrument"})
  end

  test "quantities, tolerances and range statistics", %{battery: r} do
    mass = r["facts"]["mass"]

    range =
      mass |> Map.drop(~w(value tolerance)) |> Map.merge(%{"min" => 1, "typ" => 2, "max" => 3})

    for bad <- [
          Map.put(mass, "unit", "KG"),
          Map.put(mass, "max", 1),
          Map.drop(mass, ~w(value tolerance)),
          put_in(mass, ["tolerance", "minus"], -1),
          Map.put(range, "min", 4),
          Map.put(range, "tolerance", mass["tolerance"]),
          Map.put(mass, "value", :null)
        ],
        do: assert(Record.issues(put_in(r, ["facts", "mass"], bad)) != [])

    assert [] ==
             Record.issues(
               put_in(r, ["facts", "mass", "tolerance"], %{
                 "kind" => "relative",
                 "plus" => 0.02,
                 "minus" => 0.02
               })
             )
  end

  test "curves need two numeric coordinates per point, ordered in either direction and attributed axes",
       %{wheel: r} do
    path = ["facts", "torque_speed", "points"]

    for points <- [[], [[1, 2]], [[1, 2, 3], [2, 4]], [[1, 3], [1, 4]], [[1, 2], [3, 4], [2, 3]]],
        do: assert(Record.issues(put_in(r, path, points)) != [])

    assert [] == Record.issues(update_in(r, path, &Enum.reverse/1))
    assert Record.issues(put_in(r, ["facts", "torque_speed", "x", "unit"], "bogus")) != []
    assert Record.issues(put_in(r, ["facts", "torque_speed", "source", "locator"], %{})) != []
  end

  test "resolve validates the pin, target, numeric fact, statistic and unit", %{
    binding: b,
    battery: r
  } do
    assert {:ok, %{"capacity_wh" => 48}} == Components.resolve(b, r)
    changed = put_in(r, ["facts", "rated_charge", "source", "note"], "New annotation")
    assert {:error, _} = Components.resolve(b, changed)

    for bad <- [
          put_in(b, ["component", "id"], "other.part"),
          put_in(b, ["component", "record_revision"], "2"),
          put_in(b, ["model", "id"], " "),
          put_in(b, ["model", "variant"], ""),
          put_in(b, ["parameters", "capacity_wh", "fact"], "energy"),
          put_in(b, ["parameters", "capacity_wh", "unit"], "W"),
          put_in(b, ["parameters", "capacity_wh", "statistic"], "max")
        ],
        do: assert(match?({:error, _}, Components.resolve(bad, r)))

    assert {:error, _} = Components.resolve(%{b | "parameters" => %{}}, r)
    assert Binding.issues(put_in(b, ["parameters", "capacity_wh", "assume"], 5)) != []
  end

  test "selects a specific operating point and preserves its published unit", %{
    radio: r,
    binding: b
  } do
    b = %{
      b
      | "component" => %{
          "id" => r["id"],
          "record_revision" => r["record_revision"],
          "sha256" => Record.digest(r)
        }
    }

    for {id, expected} <- [{"output_hot", 27}, {"output_ambient", 30}, {"frequency", 2250}] do
      sel =
        if id == "frequency",
          do: %{"fact" => id, "statistic" => "typ", "unit" => "MHz"},
          else: %{"fact" => id, "statistic" => "value", "unit" => "dB[mW]"}

      assert {:ok, %{"p" => ^expected}} =
               Components.resolve(%{b | "parameters" => %{"p" => sel}}, r)
    end

    for id <- ~w(rf_output_power modulation),
        do:
          assert(
            match?(
              {:error, _},
              Components.resolve(put_in(b, ["parameters", "capacity_wh", "fact"], id), r)
            )
          )
  end
end
