defmodule OrbitalWorkbench.CatalogTest do
  use OrbitalWorkbench.DataCase
  alias OrbitalWorkbench.{Catalog, Workbench}
  alias OrbitalWorkbench.Catalog.{Intent, Planner}
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.MissionAnalysis.Resource.{Battery, ReactionWheels, Thermal}

  setup do
    Workbench.ensure_examples!()
    parts = Map.new(Catalog.list_components(), &{&1.name, &1})
    %{parts: parts, craft: hd(Workbench.list_spacecraft())}
  end

  defp part(parts, name), do: Map.fetch!(parts, name).id

  defp assembly(entries) do
    Map.put(
      Intent.empty(),
      "parts",
      for(
        {{id, qty, placement}, i} <- Enum.with_index(entries),
        do: %{"id" => "p#{i}", "component_id" => id, "quantity" => qty, "placement" => placement}
      )
    )
  end

  test "startup and saves prepare inspectors for the current revision", %{parts: parts} do
    alias OrbitalWorkbench.Catalog.Cache
    battery = parts["Generic Li-ion pack · 100 Wh"]
    Catalog.warm_inspectors()
    assert {:ok, _} = Cache.lookup(:inspector, {battery.id, battery.sha256})
    assert {:ok, copy} = Catalog.duplicate_component(battery.id)
    assert {:ok, first} = Cache.lookup(:inspector, {copy.id, copy.sha256})
    assert first.history == ["1"]
    assert {:ok, edited} = Catalog.update_component(copy.id, %{"record" => copy.record})
    assert {:ok, second} = Cache.lookup(:inspector, {edited.id, edited.sha256})
    assert second.history == ["2", "1"]
    assert second == Catalog.inspector(Catalog.get_component!(copy.id))
  end

  test "built-in generic parts seed once, validate, and are read-only", %{parts: parts} do
    count = map_size(parts)
    assert count == 9

    assert length(Catalog.list_components()) == count
    battery = parts["Generic Li-ion pack · 100 Wh"]
    assert battery.origin == "built_in"
    assert {:error, msg} = Catalog.update_component(battery.id, %{"name" => "Mine"})
    assert msg =~ "read-only"
    assert {:ok, copy} = Catalog.duplicate_component(battery.id)
    assert copy.origin == "team"

    assert {:ok, renamed} =
             Catalog.update_component(copy.id, %{
               "record" => put_in(copy.record, ~w(part name), "Our pack")
             })

    assert renamed.name == "Our pack"
  end

  test "a design built from parts compiles into valid library models and derives study fields", %{
    parts: parts,
    craft: craft
  } do
    wheel = part(parts, "Generic medium wheel · 1 N·m·s")

    a =
      assembly([
        {part(parts, "Generic Li-ion pack · 500 Wh"), 2, nil},
        {part(parts, "Generic deployable panel · 2 m²"), 1, %{"normal" => [0, 1, 0]}},
        {part(parts, "Generic deployable panel · 2 m²"), 1, %{"normal" => [0, -1, 0]}},
        {wheel, 1, %{"axis" => [1, 0, 0]}},
        {wheel, 1, %{"axis" => [0, 1, 0]}},
        {wheel, 1, %{"axis" => [0, 0, 1]}},
        {part(parts, "Generic flat mirror · 400 m²"), 1, nil}
      ])
      |> put_in(["bus", "structure_mass_kg"], 150)

    assert {:ok, saved} = Catalog.save_assembly(craft, a)
    compiled = Catalog.compile(saved)
    assert compiled["issues"] == []
    b = compiled["budgets"]
    assert_in_delta b["mass_kg"], 150 + 8 + 9 + 4.8 + 60, 1.0e-9
    assert b["battery_capacity_wh"] == 1000
    assert_in_delta b["battery_usable_wh"], 800, 1.0e-9
    assert_in_delta b["solar_peak_w"], 2 * 2 * 0.29 * 1361 * 0.9, 1.0e-6
    assert b["steady_load_w"] == 9

    # The study-facing configuration now follows the parts.
    assert_in_delta saved.configuration["dry_mass_kg"], b["mass_kg"], 1.0e-9
    assert saved.configuration["payloads"]["illumination"]["mirror_area_m2"] == 400
    assert_in_delta saved.configuration["resource_budgets"]["energy_wh"], 800, 1.0e-9

    # Each compiled resource model is accepted by the library itself.
    prepared = ReferenceMission.prepare!(Workbench.template("reference_illumination"))
    asset = hd(prepared.assets)

    models =
      Map.new(
        compiled["resource_models"],
        &{&1["model"], &1["configuration"]}
      )

    for {module, model} <- [
          {Battery, "battery"},
          {ReactionWheels, "reaction_wheels"},
          {Thermal, "thermal"}
        ] do
      assert elem(module.prepare(asset, prepared.context, models[model]), 0) == :ok
    end

    assert length(models["battery"]["generation"]["panels"]) == 2
    assert_in_delta models["battery"]["reserve_wh"], 200, 1.0e-9
  end

  test "redundant and skewed wheels are ready and missing ratings are reported", %{
    parts: parts,
    craft: craft
  } do
    wheel = part(parts, "Generic small wheel · 0.05 N·m·s")

    four =
      for axis <- [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 1, 1]], do: {wheel, 1, %{"axis" => axis}}

    compiled = Planner.preview(assembly(four), Catalog.components_map())

    assert %{"detailed_planning" => %{"ready" => true}} =
             OrbitalWorkbench.Missions.Compiler.detailed_planning(craft, compiled)

    row = Enum.find(compiled["resource_models"], &(&1["model"] == "reaction_wheels"))

    assert length(row["configuration"]["initial_momentum_nms"]) == 4

    skewed = Planner.preview(assembly(tl(four)), Catalog.components_map())

    assert %{"detailed_planning" => %{"ready" => true}} =
             OrbitalWorkbench.Missions.Compiler.detailed_planning(craft, skewed)

    flat = Planner.preview(assembly(Enum.take(four, 2) ++ [hd(four)]), Catalog.components_map())
    assert Enum.any?(flat["issues"], &(&1["message"] =~ "rank three"))

    {:ok, sparse} =
      Catalog.create_component(%{
        "record" =>
          update_in(
            parts["Generic Li-ion pack · 100 Wh"].record,
            ["facts"],
            &Map.take(&1, ["capacity_wh"])
          )
      })

    compiled = Planner.preview(assembly([{sparse.id, 1, nil}]), Catalog.components_map())
    assert Enum.any?(compiled["issues"], &(&1["message"] =~ "mass"))
    refute Enum.any?(compiled["resource_models"], &(&1["model"] == "battery"))
  end

  test "previewing a swap or an addition reports the budgets and new issues that choosing it would give",
       %{parts: parts, craft: craft} do
    wheel = part(parts, "Generic medium wheel · 1 N·m·s")
    a = assembly(for axis <- [[1, 0, 0], [0, 1, 0], [0, 0, 1]], do: {wheel, 1, %{"axis" => axis}})
    {:ok, saved} = Catalog.save_assembly(craft, Map.put(a, "targets", %{"mass_kg" => 300}))
    line = hd(saved.assembly["parts"])["id"]
    big = part(parts, "Generic large wheel · 12 N·m·s")

    [swap] = Catalog.preview_parts(saved, line, [big])
    base_mass = Catalog.compile(saved)["budgets"]["mass_kg"]
    assert_in_delta swap["budgets"]["mass_kg"] - base_mass, 5.0 - 1.6, 1.0e-9
    assert swap["new_issues"] == []
    assert swap["budgets"]["targets"] == %{"mass_kg" => 300}

    [add] = Catalog.preview_parts(saved, nil, [wheel])
    assert add["new_issues"] == []

    assert {:error, _} =
             Catalog.save_assembly(saved, Map.put(saved.assembly, "targets", %{"mass_kg" => -1}))
  end

  test "previews say whether detailed planning could fly the design as it would be",
       %{parts: parts, craft: craft} do
    wheel = part(parts, "Generic medium wheel · 1 N·m·s")
    verdict = &OrbitalWorkbench.Missions.Compiler.detailed_planning/2
    two = assembly(for axis <- [[1, 0, 0], [0, 1, 0]], do: {wheel, 1, %{"axis" => axis}})
    {:ok, saved} = Catalog.save_assembly(craft, two)

    # The third wheel takes the axis the other two leave free, so the set works.
    [add] = Catalog.preview_parts(saved, nil, [wheel], verdict)
    assert add["placement"] == %{"axis" => [0, 0, 1]}
    assert add["detailed_planning"] == %{"ready" => true}
    assert add["budgets"]["wheel_count"] == 3

    {:ok, three} =
      Catalog.save_assembly(
        saved,
        assembly(for axis <- [[1, 0, 0], [0, 1, 0], [0, 0, 1]], do: {wheel, 1, %{"axis" => axis}})
      )

    removal = Catalog.preview_removal(three, hd(three.assembly["parts"])["id"], verdict)
    assert removal["detailed_planning"] == %{"ready" => false}
    assert Enum.any?(removal["new_issues"], &(&1["message"] =~ "three wheels"))
    assert Catalog.preview_removal(three, "no-such-line", verdict) == nil

    # Without an annotation the preview carries only budgets and issues.
    [plain] = Catalog.preview_parts(saved, nil, [wheel])
    refute Map.has_key?(plain, "detailed_planning")
  end

  test "parts in use can't be deleted, and a flat design can switch to parts", %{
    parts: parts,
    craft: craft
  } do
    assert {:ok, built} = Catalog.build_from_parts(craft)
    [%{"component_id" => mirror_id}] = built.assembly["parts"]
    assert {:error, msg} = Catalog.delete_component(mirror_id)
    assert msg =~ "used by"
    assert built.assembly["bus"]["structure_mass_kg"] == 250
    assert [%{"line_id" => "p1"} | _] = Catalog.compile(built)["issues"]
    assert {:ok, built} = Catalog.allocate_mass(built, mirror_id, 60)
    assert Catalog.compile(built)["budgets"]["mass_kg"] == 250
    assert Catalog.compile(built)["payloads"]["illumination"]["mirror_area_m2"] == 400

    assert {:error, _} =
             Catalog.save_assembly(
               built,
               assembly([{part(parts, "Generic Li-ion pack · 100 Wh"), 0, nil}])
             )
  end

  test "mounts follow selected models, including a panel awaiting its efficiency", %{parts: parts} do
    panel = parts["Generic deployable panel · 2 m²"]

    {:ok, partial} =
      Catalog.create_component(%{
        "record" => update_in(panel.record, ["facts"], &Map.take(&1, ["mass_kg"]))
      })

    components = Catalog.components_map()
    a = assembly([{partial.id, 1, %{"normal" => [0, 1, 0]}}])
    assert is_nil(Catalog.placement_for(partial, [], components))
    {doc, _, _} = Intent.document(a, components)
    refute Map.has_key?(hd(doc["instances"]), "mounting")
    result = Planner.preview(a, components)
    assert result["budgets"]["mass_kg"] == 4.5
    assert [%{"message" => message}] = result["issues"]
    assert message =~ "no selected behavior"
  end

  test "explicit range selections survive identity edits and mirror mass allocation", %{
    craft: craft
  } do
    {:ok, built} = Catalog.build_from_parts(craft)
    id = hd(built.assembly["parts"])["component_id"]
    mirror = Catalog.get_component!(id)

    record =
      update_in(mirror.record, ~w(facts reflectivity), fn f ->
        f |> Map.delete("value") |> Map.merge(%{"typ" => 0.8, "max" => 0.9})
      end)

    [variant] = Map.keys(Catalog.selections(mirror))
    choices = put_in(Catalog.selections(mirror), [variant, "reflectivity", "statistic"], "typ")
    {:ok, chosen} = Catalog.update_component(id, %{"record" => record, "selections" => choices})

    {:ok, edited} =
      Catalog.update_component(id, %{"record" => Map.put(chosen.record, "notes", "Edited")})

    assert Catalog.selections(edited) == choices
    bad = update_in(edited.record, ~w(facts reflectivity), &Map.delete(&1, "typ"))
    assert {:error, [%{"path" => path}]} = Catalog.update_component(id, %{"record" => bad})
    assert path == "$.selections.#{variant}.reflectivity"
    assert {:ok, saved} = Catalog.allocate_mass(built, id, 30)
    assert Catalog.compile(saved)["payloads"]["illumination"]["reflectivity"] == 0.8
    assert Catalog.selections(Catalog.get_component!(id))[variant] == choices[variant]
  end

  test "peak generation uses the instantiated irradiance and conversion", %{parts: parts} do
    a =
      assembly([
        {part(parts, "Generic Li-ion pack · 500 Wh"), 1, nil},
        {part(parts, "Generic deployable panel · 2 m²"), 1, nil}
      ])

    inputs =
      Map.put(OrbitalWorkbench.Missions.Conditions.defaults(), "solar_irradiance_w_m2", 1000)

    result = Planner.run(a, Catalog.components_map(), inputs)
    assert_in_delta result["budgets"]["solar_peak_w"], 522, 1.0e-8
  end

  test "conditioner input limit and conversion come from the installed binding", %{parts: parts} do
    alias Orbital.Components.Catalog, as: Library
    snapshot = Library.snapshot!()

    [battery, conditioner] =
      for {record_id, revision} <- [{"example.battery", "2"}, {"example.conditioner", "1"}] do
        r = Library.record(snapshot, record_id, revision)

        selections =
          for b <- Library.bindings(snapshot),
              b["component"]["id"] == record_id,
              b["component"]["record_revision"] == revision,
              into: %{},
              do: {b["model"]["variant"], b["parameters"]}

        {:ok, c} = Catalog.create_component(%{"record" => r, "selections" => selections})
        c
      end

    a =
      assembly([
        {battery.id, 1, nil},
        {conditioner.id, 1, nil},
        {part(parts, "Generic deployable panel · 2 m²"), 1, nil}
      ])

    params =
      Map.new(
        ~w(cell_charge_efficiency cell_discharge_efficiency),
        &{&1, Intent.input(0.95, "1")}
      )

    settings =
      Map.put(OrbitalWorkbench.Missions.Conditions.defaults(), "max_depth_of_discharge", 0.8)

    result = Planner.run(Map.put(a, "parameters", params), Catalog.components_map(), settings)
    assert result["issues"] == []
    assert result["budgets"]["solar_peak_w"] == 144
    refute Map.has_key?(result["design"]["parameters"], "bus_efficiency")
  end
end
