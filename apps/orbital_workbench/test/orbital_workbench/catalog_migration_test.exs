defmodule OrbitalWorkbench.CatalogMigrationTest do
  use OrbitalWorkbench.DataCase
  alias OrbitalWorkbench.{Catalog, Workbench}
  alias OrbitalWorkbench.Catalog.{Store, Intent, Planner}
  @moduletag :tmp_dir
  @stamp "2026-02-01 00:00:00.000000"

  @generic_source %{
    "id" => "generic",
    "title" => "Workbench generic part · illustrative values, not a vendor datasheet",
    "revision" => "1"
  }

  @built_ins [
    {"battery", "Generic Li-ion pack · 100 Wh",
     %{
       "capacity_wh" => 100,
       "max_depth_of_discharge" => 0.8,
       "charge_efficiency" => 0.95,
       "discharge_efficiency" => 0.95,
       "mass_kg" => 0.8
     }},
    {"battery", "Generic Li-ion pack · 500 Wh",
     %{
       "capacity_wh" => 500,
       "max_depth_of_discharge" => 0.8,
       "charge_efficiency" => 0.95,
       "discharge_efficiency" => 0.95,
       "mass_kg" => 4.0
     }},
    {"solar_panel", "Generic body panel · 0.5 m²",
     %{
       "area_m2" => 0.5,
       "cell_efficiency" => 0.29,
       "conditioning_efficiency" => 0.9,
       "mass_kg" => 1.2
     }},
    {"solar_panel", "Generic deployable panel · 2 m²",
     %{
       "area_m2" => 2.0,
       "cell_efficiency" => 0.29,
       "conditioning_efficiency" => 0.9,
       "mass_kg" => 4.5
     }},
    {"reaction_wheel", "Generic small wheel · 0.05 N·m·s",
     %{
       "momentum_capacity_nms" => 0.05,
       "max_torque_nm" => 0.005,
       "mass_kg" => 0.25,
       "steady_power_w" => 0.6
     }},
    {"reaction_wheel", "Generic medium wheel · 1 N·m·s",
     %{
       "momentum_capacity_nms" => 1.0,
       "max_torque_nm" => 0.05,
       "mass_kg" => 1.6,
       "steady_power_w" => 3
     }},
    {"reaction_wheel", "Generic large wheel · 12 N·m·s",
     %{
       "momentum_capacity_nms" => 12,
       "max_torque_nm" => 0.2,
       "mass_kg" => 5.0,
       "steady_power_w" => 10
     }},
    {"illumination_mirror", "Generic flat mirror · 400 m²",
     %{
       "mirror_area_m2" => 400,
       "mirror_max_dimension_m" => 20,
       "reflectivity" => 0.9,
       "max_mirror_incidence_deg" => 80,
       "max_tracking_rate_deg_s" => 2,
       "mass_kg" => 60
     }},
    {"imaging_camera", "Legacy camera · example operating assumptions",
     %{
       "focal_length_m" => 0.58,
       "pixel_pitch_m" => 5.5e-6,
       "columns" => 4096,
       "rows" => 3072,
       "bits_per_sample" => 10,
       "compression_ratio" => 1,
       "idle_power_w" => 2.75,
       "imaging_power_w" => 6.75,
       "max_off_nadir_deg" => 30,
       "max_tracking_rate_deg_s" => 1,
       "mass_kg" => 1.26
     }}
  ]

  @keys ~w(generic.battery_1 generic.battery_2 generic.solar_panel_8 generic.solar_panel_9 generic.reaction_wheel_7 generic.reaction_wheel_6 generic.reaction_wheel_5 generic.flat_mirror_3 generic.imaging_camera_4)

  defp legacy_sheet(values) do
    Map.new(values, fn {k, v} ->
      {k, %{"value" => v, "source" => %{"document" => "generic"}, "verified" => false}}
    end)
  end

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

    lines =
      if length(lines) == 7 do
        axes = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]

        Enum.take(lines, 4) ++
          Enum.zip_with(Enum.drop(lines, 4), axes, fn line, axis ->
            Map.put(line, "placement", %{"axis" => axis})
          end)
      else
        lines
      end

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
      for {key, {kind, name, values}} <- Enum.zip(@keys, @built_ins), into: %{} do
        {key, insert(kind, name, legacy_sheet(values), [@generic_source], "built_in")}
      end

    {_, _, pack} = Enum.at(@built_ins, 1)

    team =
      insert(
        "battery",
        "Team pack",
        legacy_sheet(
          Map.merge(pack, %{"capacity_wh" => 250, "max_depth_of_discharge" => 0.6, "mass_kg" => 2})
        ),
        [@generic_source]
      )

    panel = ids["generic.solar_panel_9"]
    medium = ids["generic.reaction_wheel_6"]

    budgets =
      for battery <- [ids["generic.battery_2"], team] do
        craft([battery, panel, panel, ids["generic.flat_mirror_3"], medium, medium, medium])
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
        Map.new(Map.delete(elem(Enum.at(@built_ins, 7), 2), "mass_kg"), fn {k, v} ->
          {k, %{"value" => v}}
        end),
        []
      )

    converted = craft([flat])
    Ecto.Migrator.run(Repo, migrations, :up, all: true, log: false)
    parts = Catalog.components_map()

    for {key, id} <- ids do
      assert parts[id].id == id
      assert parts[id].record == built[key].record
    end

    # Basic kg = pack + 2 × 4.5 + 60 + 3 × 1.6. Usable Wh = capacity × DoD. Peak W = 4 × 0.29 × 1361 × 0.9.
    for {id, {kg, capacity, usable}} <- Enum.zip(budgets, [{77.8, 500, 400}, {75.8, 250, 150}]) do
      compiled = Catalog.compile(Workbench.get_spacecraft!(id))
      assert compiled["issues"] == []
      b = compiled["budgets"]
      assert_in_delta b["mass_kg"], kg, 1.0e-8
      assert b["battery_capacity_wh"] == capacity
      assert_in_delta b["battery_usable_wh"], usable, 1.0e-8
      assert_in_delta b["solar_peak_w"], 1420.884, 1.0e-8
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

    assert Repo.query!("SELECT count(*) FROM component_revisions").rows == [[6]]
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
