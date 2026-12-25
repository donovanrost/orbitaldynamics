defmodule OrbitalWorkbench.CatalogMigrationTest do
  use OrbitalWorkbench.DataCase
  alias OrbitalWorkbench.{Catalog, Workbench}
  alias OrbitalWorkbench.Catalog.{Store, Intent, Planner}
  @moduletag :tmp_dir
  @stamp "2026-02-01 00:00:00.000000"

  setup_all do
    migrations =
      for file <-
            Path.wildcard(Application.app_dir(:orbital_workbench, "priv/repo/migrations/*.exs")) do
        {version, _} = Integer.parse(Path.basename(file))
        [module_name] = Regex.run(~r/defmodule (\S+)/, File.read!(file), capture: :all_but_first)
        module = Module.concat([module_name])
        unless Code.ensure_loaded?(module), do: Code.require_file(file)
        {version, module}
      end

    %{migrations: migrations}
  end

  setup %{tmp_dir: tmp, migrations: migrations} do
    db =
      start_supervised!(
        {Repo,
         name: nil,
         database: Path.join(tmp, "catalog.db"),
         pool: DBConnection.ConnectionPool,
         pool_size: 1}
      )

    Repo.put_dynamic_repo(db)
    Ecto.Migrator.run(Repo, migrations, :up, to: 20_261_107_000_001, log: false)
    :ok
  end

  defp insert(kind, name, sheet, docs, origin \\ "team") do
    id = Ecto.UUID.generate()

    Repo.insert_all("components", [
      %{
        id: id,
        kind: kind,
        name: name,
        origin: origin,
        datasheet: Jason.encode!(sheet),
        sources: Jason.encode!(Enum.map(docs, &Jason.encode!/1)),
        inserted_at: @stamp,
        updated_at: @stamp
      }
    ])

    id
  end

  defp craft(ids) do
    id = Ecto.UUID.generate()

    lines =
      for {part, n} <- Enum.with_index(ids),
          do: %{"id" => "old-#{n}", "component_id" => part, "quantity" => 1, "placement" => nil}

    a = Map.put(Intent.empty(), "parts", lines)

    Repo.insert_all("spacecraft", [
      %{
        id: id,
        name: "Assembly",
        assembly: Jason.encode!(a),
        configuration: "{}",
        inserted_at: @stamp,
        updated_at: @stamp
      }
    ])

    id
  end

  test "SQLite replacement preserves values, UUIDs, source references and editable design settings",
       %{migrations: migrations} do
    {_, built} = Store.generic()

    ids =
      for {key, c} <- built, into: %{} do
        sheet = Map.new(c.record["facts"], fn {k, f} -> {k, Map.take(f, ["value"])} end)
        kind = if c.kind == "flat_mirror", do: "illumination_mirror", else: c.kind
        {key, insert(kind, c.name, sheet, [], "built_in")}
      end

    docs = [
      %{"id" => "doc-a", "title" => "Report"},
      %{"id" => "doc_a", "title" => "Appendix", "revision" => "C"}
    ]

    sheet = %{
      "capacity_wh" => %{
        "value" => 40,
        "source" => %{"document" => "doc-a", "page" => 3},
        "verified" => true
      },
      "nominal_voltage_v" => %{"value" => 12, "source" => %{"document" => "doc_a"}}
    }

    measured = insert("battery", "Measured", sheet, docs)
    duplicate = insert("battery", "Copy", sheet, docs)

    part_only =
      insert("battery", "Partial", %{"capacity_wh" => %{"value" => 41}}, Enum.take(docs, 1))

    empty = insert("battery", "Pending", %{}, [])
    mirror = ids["generic.flat_mirror_3"]
    camera = ids["generic.imaging_camera_4"]
    wheel = ids["generic.reaction_wheel_5"]
    a = craft([mirror, camera])
    mixed = craft([ids["generic.battery_1"], ids["generic.battery_2"]])
    two = craft([wheel, wheel])

    flat =
      insert(
        "illumination_mirror",
        "Converted",
        Map.new(Map.delete(built["generic.flat_mirror_3"].record["facts"], "mass_kg"), fn {k, f} ->
          {k, Map.take(f, ["value"])}
        end),
        []
      )

    converted = craft([flat])
    Ecto.Migrator.run(Repo, migrations, :up, all: true, log: false)
    parts = Catalog.components_map()

    for {key, id} <- ids do
      assert parts[id].record == built[key].record
    end

    for id <- [measured, duplicate] do
      r = parts[id].record
      assert r["curation"]["transcribed_on"] == "2026-02-01"
      assert r["part"]["manufacturer"] == "Unknown"
      assert r["notes"] =~ "Unknown publisher"
      assert r["notes"] =~ "Undated document"

      assert %{
               "value" => 40,
               "unit" => "Wh",
               "source" => %{"locator" => %{"page" => "3"}, "document" => doc, "note" => note}
             } = r["facts"]["capacity_wh"]

      assert Jason.decode!(note)["verified"]
      assert r["documents"][doc]["revision"] == "undated"

      assert %{
               "value" => 12,
               "unit" => "V",
               "source" => %{"document" => other, "transcription" => "assumed"}
             } = r["facts"]["nominal_voltage_v"]

      assert other != doc
      assert r["documents"][other]["title"] == "Appendix"
    end

    assert parts[measured].record["id"] != parts[duplicate].record["id"]

    assert %{"document" => "document_1", "transcription" => "assumed"} =
             parts[part_only].record["facts"]["capacity_wh"]["source"]

    assert parts[empty].record["facts"]["catalog_status"]["value"] == "No measurements supplied"
    saved = Workbench.get_spacecraft!(a).assembly
    assert saved["parameters"]["max_tracking_rate_deg_s"]["value"] == 1
    assert saved["parameters"]["compression_ratio"]["value"] == 1
    assert saved["parameters"]["max_mirror_incidence_deg"]["value"] == 80
    assert Enum.all?(saved["parts"], &String.starts_with?(&1["id"], "line_"))
    assert Planner.preview(saved, parts)["payloads"]["imaging"]["columns"] == 4096

    for {id, message} <- [
          {mixed, "share one binding"},
          {two, "three wheels"},
          {converted, "mass binding"}
        ] do
      assert Enum.any?(
               Catalog.compile(Workbench.get_spacecraft!(id))["issues"],
               &(&1["message"] =~ message)
             )
    end

    assert Repo.query!("SELECT count(*) FROM component_revisions").rows == [[5]]
  end

  test "a malformed measurement rolls back the entire table replacement", %{
    migrations: migrations
  } do
    insert("battery", "Good", %{}, [])
    id = insert("battery", "Bad", %{"capacity_wh" => %{"value" => "unknown"}}, [])

    assert_raise RuntimeError, ~r/#{id}.*capacity_wh/, fn ->
      Ecto.Migrator.run(Repo, migrations, :up, all: true, log: false)
    end

    assert length(Repo.query!("SELECT datasheet FROM components").rows) == 2

    assert Repo.query!("SELECT name FROM sqlite_master WHERE name='component_revisions'").rows ==
             []
  end
end
