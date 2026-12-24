defmodule Orbital.MissionReference.DesignTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Components.{Binding, Catalog, Compilation}
  alias Orbital.MissionReference.{Attitude.Reference, Design}

  setup_all do
    %{
      snapshot: Catalog.snapshot!(),
      conditions: read(:orbital_components, "priv/examples/spacecraft_conditions.json"),
      design: read(:orbital_components, "priv/examples/spacecraft_design.json"),
      mission:
        read(:orbital_mission_reference, "priv/studies/reflect_like_assessment_reference.json"),
      study:
        read(:orbital_mission_reference, "priv/studies/reflect_like_assessment_planning.json")
    }
  end

  defp read(app, path), do: Application.app_dir(app, path) |> File.read!() |> Catalog.decode!()

  test "installed units independently bind thermal capacities, limits, heaters and surfaces",
       ctx do
    design = read(:orbital_components, "priv/examples/network_design.json")
    conditions = read(:orbital_components, "priv/examples/network_conditions.json")
    assert {:ok, compiled} = Design.compile(design, ctx.snapshot)
    assert {:ok, result} = Design.instantiate(compiled, conditions)
    row = Enum.find(result.hardware["resources"], &(&1["model"] == "thermal_network"))
    assert [a, b, m] = row["configuration"]["nodes"]
    assert [a["id"], b["id"], m["id"]] == ~w(packs_1 packs_2 mirror)

    assert a["heat_capacity_j_k"] == 850 and b["operating"] == [273, 313] and
             m["survival"] == [190, 360]

    assert a["initial_temperature_k"] == 275

    assert {:error, _} =
             Design.instantiate(
               compiled,
               put_in(conditions, ["initial_state", "network_state", "value", "heaters"], %{})
             )
  end

  test "pinned drive limits, mounting, and unique panel association", ctx do
    drive = read(:orbital_components, "priv/examples/drive_instance.json")
    panel = ["instances", Access.at(1), "mounting", Access.at(0)]

    design =
      ctx.design
      |> update_in(["instances"], &(&1 ++ [drive]))
      |> put_in(panel ++ ["drive"], "motor")

    assert {:ok, result} = Design.compile(design, ctx.snapshot)
    [battery | _] = result.hardware["resources"]
    [p] = battery["configuration"]["generation"]["panels"]
    assert [%{"max_accel_deg_s2" => 0.2, "axis_body" => [0, 1, 0]}] = p["drive"]["joints"]

    assert {:error, _} =
             Design.compile(put_in(design, panel ++ ["drive"], "missing"), ctx.snapshot)

    assert {:error, _} =
             Design.compile(
               put_in(
                 design,
                 [
                   "instances",
                   Access.at(-1),
                   "mounting",
                   Access.at(0),
                   "joints",
                   Access.at(0),
                   "initial_deg"
                 ],
                 180
               ),
               ctx.snapshot
             )

    duplicate =
      design
      |> put_in(["instances", Access.at(1), "quantity"], 2)
      |> update_in(["instances", Access.at(1), "mounting"], &(&1 ++ &1))

    assert {:error, _} = Design.compile(duplicate, ctx.snapshot)
  end

  defp expected_hardware(ctx) do
    [battery, wheels, node] = ctx.study["resources"]["assets"]["demo-1"]

    generation = %{
      "kind" => "solar_array",
      "solar_irradiance_w_m2" => 1361,
      "bus_efficiency" => 0.9,
      "shadow_model" => "cylindrical_point_sun",
      "panels" => [
        %{"id" => "panel-1", "area_m2" => 2, "efficiency" => 0.3, "normal_body" => [1, 0, 0]}
      ]
    }

    battery =
      update_in(
        battery,
        ["configuration"],
        &Map.merge(&1, %{"capacity_wh" => 96, "generation" => generation})
      )

    wheels =
      update_in(
        wheels,
        ["configuration"],
        &Map.merge(&1, %{
          "momentum_capacity_nms" => [0.2, 0.2, 0.2],
          "max_motor_torque_nm" => [0.02, 0.02, 0.02]
        })
      )

    %{"resources" => [battery, wheels, node], "payloads" => hd(ctx.mission["assets"])["payloads"]}
  end

  test "the catalog compiles a redundant array and its surviving skewed triad", ctx do
    d = 1 / :math.sqrt(3)
    axes = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [d, d, d]]

    for active <- [axes, tl(axes)] do
      n = length(active)

      design =
        update_in(ctx.design, ["instances", Access.at(2)], fn wheel ->
          %{wheel | "quantity" => n, "mounting" => Enum.map(active, &%{"axis_body" => &1})}
        end)

      allocation = %{
        "value" => "minimax",
        "source" => ctx.conditions["policy"]["unload_modes"]["source"]
      }

      conditions =
        ctx.conditions
        |> put_in(["initial_state", "initial_momentum_nms", "value"], List.duplicate(0, n))
        |> put_in(["policy", "allocation"], allocation)

      assert {:ok, c} = Design.compile(design, ctx.snapshot)
      assert {:ok, applied} = Design.instantiate(c, conditions)
      config = Enum.at(applied.hardware["resources"], 1)["configuration"]
      assert config["wheel_axes_body"] == active
      assert config["allocation"] == "minimax"

      assert applied.evidence["provenance"]["$.resources[1].configuration.allocation"][
               "condition"
             ]["subtree_path"] == "$.policy.allocation.value"
    end
  end

  test "study headroom has a condition origin", ctx do
    param = %{ctx.design["parameters"]["bus_efficiency"] | "value" => 0.125}
    conditions = put_in(ctx.conditions, ["policy", "torque_headroom_fraction"], param)
    {:ok, c} = Design.compile(ctx.design, ctx.snapshot)
    {:ok, applied} = Design.instantiate(c, conditions)

    assert Enum.at(applied.hardware["resources"], 1)["configuration"]["torque_headroom_fraction"] ==
             0.125

    assert applied.evidence["provenance"]["$.resources[1].configuration.torque_headroom_fraction"][
             "condition"
           ]["subtree_path"] == "$.policy.torque_headroom_fraction.value"
  end

  test "hardware and conditions independently trace effective planning inputs", ctx do
    assert {:ok, c} = Design.compile(ctx.design, ctx.snapshot)
    {:ok, applied} = Design.instantiate(c, ctx.conditions)
    assert applied.hardware == expected_hardware(ctx)
    assert [] == Compilation.issues(c.evidence)
    assert_origins(c.hardware, "$", c.evidence["provenance"])
    origins = Map.merge(c.evidence["provenance"], applied.evidence["provenance"])
    assert_origins(applied.hardware, "$", origins)

    assert origins["$.payloads.illumination.solar_irradiance_w_m2"] ==
             origins["$.resources[0].configuration.generation.solar_irradiance_w_m2"]

    for entry <- c.evidence["selections"] do
      inst = Enum.find(ctx.design["instances"], &(&1["id"] == entry["instance"]))
      assert entry["binding"] in inst["bindings"]

      assert entry["component"] ==
               ctx.snapshot.bindings[
                 {entry["binding"]["id"], entry["binding"]["binding_revision"]}
               ]["component"]
    end

    reordered = ctx.design |> Enum.reverse() |> Map.new()
    assert {:ok, ^c} = Design.compile(reordered, ctx.snapshot)

    record =
      Catalog.record(ctx.snapshot, "example.battery", "1") |> Map.put("id", "spares.battery")

    {:ok, spare} =
      Catalog.layer(
        %{"records/spare.json" => IO.iodata_to_binary(:json.encode(record))},
        %{"id" => "spares", "namespaces" => ["spares"]}
      )

    {:ok, extended} = Catalog.compose([Catalog.builtin(), spare])

    assert {:ok, other} = Design.compile(ctx.design, extended)
    assert c.evidence["hardware_sha256"] == other.evidence["hardware_sha256"]
    refute Encoding.content_digest(c.evidence) == Encoding.content_digest(other.evidence)
  end

  test "pinned conditioning and balanced packs derive bus limits and conversion factors", ctx do
    d = read(:orbital_components, "priv/examples/conditioned_spacecraft_design.json")
    assert {:ok, c} = Design.compile(d, ctx.snapshot)
    config = hd(c.hardware["resources"])["configuration"]
    assert config["charge_efficiency"] == 0.8 * 0.95
    assert config["discharge_efficiency"] == 0.75 * 0.9
    assert config["max_charge_bus_w"] == 2 * 24 / 0.8
    assert config["max_discharge_bus_w"] == 2 * 48 * 0.75

    {:ok, applied} =
      Design.instantiate(
        c,
        read(:orbital_components, "priv/examples/conditioned_spacecraft_conditions.json")
      )

    assert_in_delta hd(applied.hardware["resources"])["configuration"]["reserve_wh"], 4.8, 1.0e-12
    assert config["generation"]["max_array_input_w"] == 160
    origins = c.evidence["provenance"]
    path = "$.resources[0].configuration."

    assert origins[path <> "max_charge_bus_w"]["derived"]["inputs"] == [
             "$.instances[0].quantity",
             "$.instances[0].bindings[0]",
             ~s($snapshot.bindings["example.battery_binding"]["2"].parameters.max_charge_terminal_w),
             "$.instances[4].bindings[0]",
             ~s($snapshot.bindings["example.conditioner_binding"]["1"].parameters.charge_regulator_efficiency)
           ]

    assert_origins(c.hardware, "$", origins)

    for name <-
          ~w(bus_efficiency charge_regulator_efficiency discharge_regulator_efficiency reserve_wh) do
      shadow = put_in(d, ["parameters", name], ctx.design["parameters"]["bus_efficiency"])
      assert {:error, issues} = Design.compile(shadow, ctx.snapshot)
      assert Enum.any?(issues, &(&1["path"] == "$.parameters.#{name}"))
    end

    doubled = put_in(d, ["instances", Access.at(-1), "quantity"], 2)
    assert {:error, [%{"path" => "$.instances"}]} = Design.compile(doubled, ctx.snapshot)

    bare =
      d
      |> update_in(["instances"], &Enum.drop(&1, -1))
      |> put_in(["parameters", "bus_efficiency"], ctx.design["parameters"]["bus_efficiency"])

    assert {:error, issues} = Design.compile(bare, ctx.snapshot)

    for dir <- ~w(charge discharge),
        do: assert(Enum.any?(issues, &(&1["path"] == "$.parameters.#{dir}_regulator_efficiency")))

    explicit =
      Enum.reduce(~w(charge discharge), bare, fn dir, acc ->
        put_in(
          acc,
          ["parameters", dir <> "_regulator_efficiency"],
          ctx.design["parameters"]["charge_efficiency"]
        )
      end)

    assert {:ok, c} = Design.compile(explicit, ctx.snapshot)
    assert hd(c.hardware["resources"])["configuration"]["max_discharge_bus_w"] == 96
  end

  test "rated bindings require at least one continuous terminal power rating", ctx do
    d = read(:orbital_components, "priv/examples/conditioned_spacecraft_design.json")
    ctx = %{ctx | design: d}
    slots = ~w(max_charge_terminal_w max_discharge_terminal_w)

    for slot <- slots do
      {one, snapshot} =
        rebind(ctx, &update_in(&1, ["parameters"], fn p -> Map.delete(p, slot) end))

      assert {:ok, compiled} = Design.compile(one, snapshot)
      config = hd(compiled.hardware["resources"])["configuration"]
      refute Map.has_key?(config, String.replace(slot, "_terminal_", "_bus_"))
    end

    {empty, snapshot} =
      rebind(ctx, &update_in(&1, ["parameters"], fn p -> Map.drop(p, slots) end))

    assert {:error,
            [
              %{
                "path" => "$.instances[0].bindings[0]",
                "message" => "rate-limited battery requires at least one terminal power rating"
              }
            ]} = Design.compile(empty, snapshot)
  end

  test "mixed-origin bindings and both team record revisions compile against one snapshot", ctx do
    read_template = fn path ->
      read(:orbital_components, "priv/examples/team_catalog/" <> path)
    end

    record = read_template.("records/battery.json")
    binding = read_template.("bindings/battery.json")
    revised = Map.put(record, "record_revision", "2")

    revised_binding =
      binding
      |> Map.put("binding_revision", "2")
      |> put_in(["component", "record_revision"], "2")
      |> put_in(["component", "sha256"], Orbital.Components.Record.digest(revised))

    [_, panel | _] = ctx.design["instances"]
    panel_pin = hd(panel["bindings"])

    panel_binding =
      Catalog.binding(ctx.snapshot, panel_pin["id"], panel_pin["binding_revision"])
      |> Map.put("id", "sample.panel_binding")

    mass = Catalog.binding(ctx.snapshot, "example.battery_mass", "1")

    make_mass = fn b ->
      mass
      |> Map.put("id", "sample.battery_mass")
      |> Map.put("component", b["component"])
      |> Map.put("binding_revision", b["binding_revision"])
    end

    files =
      for {path, item} <- [
            {"records/a.json", record},
            {"records/b.json", revised},
            {"bindings/a.json", binding},
            {"bindings/b.json", revised_binding},
            {"bindings/panel.json", panel_binding},
            {"bindings/mass.json", make_mass.(binding)},
            {"bindings/mass2.json", make_mass.(revised_binding)}
          ],
          into: %{},
          do: {path, IO.iodata_to_binary(:json.encode(item))}

    build = fn files ->
      {:ok, layer} = Catalog.layer(files, %{"id" => "team", "namespaces" => ["sample"]})
      {:ok, snapshot} = Catalog.compose([Catalog.builtin(), layer])
      snapshot
    end

    install = fn design, i, b ->
      pin = b |> Map.take(~w(id binding_revision)) |> Map.put("sha256", Binding.digest(b))

      mp =
        if i == 0 do
          m = make_mass.(b)
          m |> Map.take(~w(id binding_revision)) |> Map.put("sha256", Binding.digest(m))
        else
          List.last(panel["bindings"])
        end

      design
      |> put_in(["instances", Access.at(i), "bindings"], [pin, mp])
      |> put_in(
        ["instances", Access.at(i), "component"],
        Map.take(b["component"], ~w(id record_revision))
      )
    end

    snapshot = build.(files)

    for b <- [binding, revised_binding] do
      design = ctx.design |> install.(0, b) |> install.(1, panel_binding)
      assert {:ok, result} = Design.compile(design, snapshot)
      assert [] == Compilation.issues(result.evidence)
      assert [] == Orbital.Components.FidelityReport.issues(result.fidelity)
      [battery, _, panel | _] = result.evidence["selections"]
      assert battery["component"]["record_revision"] == b["binding_revision"]

      assert battery["origin"]["component"]["documents"] == %{
               "battery_sheet" => "unpinned",
               "acceptance_test" => "not_supplied"
             }

      assert panel["origin"]["binding"]["id"] == "team"
      assert panel["origin"]["component"]["id"] == "builtin"
      [battery_row, panel_row | _] = result.fidelity["entries"]
      assert battery_row["origin"] == battery["origin"]["component"]
      assert hd(panel_row["bindings"])["origin"] == panel["origin"]["binding"]
    end

    unknown = put_in(binding, ["model", "variant"], "unknown")

    snapshot =
      build.(Map.put(files, "bindings/a.json", IO.iodata_to_binary(:json.encode(unknown))))

    assert {:error, [_ | _]} = Design.compile(install.(ctx.design, 0, unknown), snapshot)
  end

  test "an authored binding parameter only belongs to its installed model", ctx do
    {:ok, compiled} = Design.compile(ctx.design, ctx.snapshot)
    {:ok, entries} = Orbital.Components.Design.resolve(ctx.design, ctx.snapshot)
    [battery, _, panel | _] = entries
    name = "charge_efficiency"
    targets = Map.new(Design.fidelity_declarations(), &{&1["model"], &1})
    slot = targets[battery.binding["model"]]["binding_parameters"][name]
    targets = put_in(targets, [panel.binding["model"], "binding_parameters", name], slot)
    paths = %{{battery.path, name} => ["$.resources[0].configuration.charge_efficiency"]}

    report =
      Orbital.Components.Fidelity.compiled(
        ctx.design,
        ctx.snapshot,
        entries,
        compiled.evidence,
        targets,
        paths
      )

    [battery_row, panel_row | _] = report["entries"]

    assert hd(battery_row["bindings"])["parameters"][name]["hardware_paths"] ==
             paths[{battery.path, name}]

    assert hd(panel_row["bindings"])["parameters"][name] == %{"source" => "not_bound"}
  end

  defp assert_origins(value, path, origins) do
    case Map.fetch(origins, path) do
      {:ok, origin} ->
        assert Map.keys(origin) in [["fact"], ["derived"], ["parameter"], ["condition"]]

      :error when is_map(value) ->
        Enum.each(value, fn {k, v} -> assert_origins(v, path <> "." <> k, origins) end)

      :error when is_list(value) ->
        Enum.each(Enum.with_index(value), fn {v, n} ->
          assert_origins(v, "#{path}[#{n}]", origins)
        end)

      :error ->
        flunk("missing origin for #{path}")
    end
  end

  test "planning results and resource traces match the hand-authored solar, thermal, wheel and payload inputs",
       ctx do
    id = "demo-1"
    hardware = expected_hardware(ctx)
    handwritten = put_in(ctx.study, ["resources", "assets", id], hardware["resources"])
    {:ok, c} = Design.compile(ctx.design, ctx.snapshot)

    expected =
      Reference.run!(
        put_in(
          ctx.mission,
          ["assets", Access.at(0), "dry_mass_kg"],
          c.mass_budget["totals"]["with_system_margin"]
        ),
        handwritten
      )

    study =
      ctx.study
      |> update_in(["resources", "assets"], &Map.delete(&1, id))
      |> Map.put("spacecraft_designs", %{id => ctx.design})
      |> Map.put("operating_conditions", %{id => ctx.conditions})

    mission =
      update_in(ctx.mission, ["assets", Access.at(0)], &Map.drop(&1, ~w(payloads dry_mass_kg)))

    actual = Reference.run!(mission, study, catalog_snapshot: ctx.snapshot)
    assert actual["attitude_study_configuration"] == study
    assert actual["baseline_configuration"] == mission

    assert actual["design_provenance"][id]["compilation"]["catalog"] ==
             Dataset.to_map(ctx.snapshot.dataset)

    ref = actual["design_provenance"][id]
    assert ref["fidelity_sha256"] == Encoding.content_digest(ref["fidelity"])
    assert ref["fidelity"]["compilation_sha256"] == Encoding.content_digest(ref["compilation"])
    assert [] == Orbital.Components.FidelityReport.issues(ref["fidelity"])

    assert Enum.map(ref["fidelity"]["entries"], &{&1["instance"], &1["quantity"]}) ==
             Enum.map(ctx.design["instances"], &{&1["id"], &1["quantity"]})

    [battery | _] = hd(ref["fidelity"]["entries"])["bindings"]

    for name <- ~w(charge_efficiency discharge_efficiency) do
      assert battery["parameters"][name] == %{
               "source" => "design_parameter",
               "hardware_paths" => ["$.resources[0].configuration.#{name}"],
               "parameter" => ctx.design["parameters"][name]
             }
    end

    assert Map.drop(
             actual,
             ~w(design_provenance baseline_configuration attitude_study_configuration)
           ) == Map.drop(expected, ~w(baseline_configuration attitude_study_configuration))
  end

  @tag :tmp_dir
  test "final report publication retains solar diagnostics and design provenance", ctx do
    id = "demo-1"

    study =
      ctx.study
      |> update_in(["resources", "assets"], &Map.delete(&1, id))
      |> Map.put("spacecraft_designs", %{id => ctx.design})
      |> Map.put("operating_conditions", %{id => ctx.conditions})

    mission =
      update_in(ctx.mission, ["assets", Access.at(0)], &Map.drop(&1, ~w(payloads dry_mass_kg)))

    opts = [catalog_snapshot: ctx.snapshot, service_unavailable_asset_ids: [id]]
    expected = Reference.run!(mission, study, opts)
    assert [_ | _] = expected["solar_generation_diagnostics"]["models"]
    assert expected["design_provenance"][id]
    assert expected["service_unavailability"]["asset_ids"] == [id]
    path = Path.join(ctx.tmp_dir, "final.gz")

    File.open!(path, [:write], fn io ->
      Reference.run!(
        mission,
        study,
        Keyword.put(opts, :report_sink, {:gzip, &IO.binwrite(io, &1)})
      )
    end)

    assert Orbital.MissionAnalysis.ReportStream.read!(path) == expected
  end

  test "independent missing parameters and closed-world violations have paths", ctx do
    {:ok, c} = Design.compile(ctx.design, ctx.snapshot)

    for {category, name} <- [{"initial_state", "initial_wh"}, {"policy", "reserve_wh"}] do
      doc = update_in(ctx.conditions, [category], &Map.delete(&1, name))

      assert {:error, [%{"kind" => "missing_condition", "path" => path}]} =
               Design.instantiate(c, doc)

      assert path == "$.#{category}.#{name}"
    end

    for name <- ~w(capacity_wh surplus) do
      d = put_in(ctx.design, ["parameters", name], ctx.conditions["policy"]["reserve_wh"])
      assert {:error, [%{"path" => path}]} = Design.compile(d, ctx.snapshot)
      assert path == "$.parameters.#{name}"
    end
  end

  test "rejects invalid pins, orientations and unsupported installations", ctx do
    d = ctx.design

    pin = "$.instances[0].bindings[0]"

    for {index, path, value, expected, reason} <- [
          {0, ["bindings", Access.at(0), "sha256"], String.duplicate("0", 64), pin,
           "pin mismatch"},
          {0, ["bindings", Access.at(0), "binding_revision"], "stale", pin, "pin mismatch"},
          {0, ["component", "record_revision"], "stale", pin, "pin mismatch"},
          {0, ["mounting"], [%{"axis_body" => [1, 0, 0]}], "$.instances[0].mounting",
           "required unit directions"},
          {2, ["mounting", Access.at(0), "axis_body"], [2, 0, 0], "$.instances[2].mounting",
           "required unit directions"},
          {2, ["mounting", Access.at(0), "axis_body"], [0, 1, 0], "$.resources[1].configuration",
           "rank three"},
          {3, ["quantity"], 2, "$.instances", "at most one illumination"}
        ] do
      result =
        Design.compile(
          put_in(d, ["instances", Access.at(index) | path], value),
          ctx.snapshot
        )

      result =
        case result do
          {:ok, compiled} -> Design.instantiate(compiled, ctx.conditions)
          error -> error
        end

      assert {:error, issues} = result
      assert Enum.any?(issues, &(&1["path"] == expected and &1["message"] =~ reason))
    end

    pair =
      update_in(d, ["instances", Access.at(2)], fn wheel ->
        wheel |> Map.put("quantity", 2) |> Map.update!("mounting", &Enum.take(&1, 2))
      end)

    assert {:error, [%{"path" => "$.instances", "message" => "at least three wheels required"}]} =
             Design.compile(pair, ctx.snapshot)

    d =
      update_in(
        d,
        ["instances", Access.at(1)],
        &Map.merge(&1, %{"quantity" => 33, "mounting" => List.duplicate(hd(&1["mounting"]), 33)})
      )

    assert {:error, [%{"message" => "at most 32 panels supported"}]} =
             Design.compile(d, ctx.snapshot)
  end

  test "a valid pin cannot route unsupported parameters, units or variants", ctx do
    for {transform, expected} <- [
          {&put_in(&1, ["model", "id"], "unsupported.model"), "unsupported model or variant"},
          {&put_in(&1, ["model", "variant"], "unsupported"), "unsupported model or variant"},
          {&put_in(&1, ["parameters", "unexpected"], &1["parameters"]["capacity_wh"]),
           "unsupported parameter or incorrect unit for unexpected"},
          {&put_in(&1, ["parameters", "capacity_wh"], %{
             "fact" => "rated_charge",
             "statistic" => "value",
             "unit" => "A.h"
           }), "unsupported parameter or incorrect unit for capacity_wh"}
        ] do
      {design, snapshot} = rebind(ctx, transform)

      assert {:error, [%{"path" => "$.instances[0].bindings[0]", "message" => ^expected}]} =
               Design.compile(design, snapshot)
    end

    {changed, snapshot} = rebind(ctx, &Map.put(&1, "id", "example.other_battery"))
    duplicate = hd(changed["instances"]) |> Map.put("id", "spare")
    d = update_in(ctx.design, ["instances"], &(&1 ++ [duplicate]))

    assert {:error, [%{"message" => "battery packs must share one binding"}]} =
             Design.compile(d, snapshot)
  end

  test "structured generation and choice inputs omit the unit", ctx do
    for generation <- [
          %{"kind" => "constant", "power_w" => 5},
          %{
            "kind" => "piecewise_constant",
            "intervals" => [%{"starts_at_s" => 0, "ends_at_s" => 5, "power_w" => 2}]
          }
        ] do
      design =
        ctx.design
        |> update_in(["instances"], &Enum.reject(&1, fn i -> i["id"] == "panel" end))
        |> update_in(["parameters"], &Map.drop(&1, ~w(shadow_model bus_efficiency)))

      conditions =
        ctx.conditions
        |> update_in(["environment"], &Map.delete(&1, "shadow_model"))
        |> put_in(["environment", "generation"], %{
          "value" => generation,
          "source" => %{"transcription" => "assumed", "basis" => "Test scenario"}
        })

      {:ok, compiled} = Design.compile(design, ctx.snapshot)
      assert {:ok, c} = Design.instantiate(compiled, conditions)
      assert hd(c.hardware["resources"])["configuration"]["generation"] == generation
    end

    {:ok, compiled} = Design.compile(ctx.design, ctx.snapshot)
    bad = put_in(ctx.conditions, ["environment", "shadow_model", "unit"], "1")

    assert {:error, [%{"path" => "$.environment.shadow_model.unit"}]} =
             Design.instantiate(compiled, bad)
  end

  defp rebind(ctx, transform) do
    original = hd(hd(ctx.design["instances"])["bindings"])
    binding = transform.(ctx.snapshot.bindings[{original["id"], original["binding_revision"]}])
    pin = Map.take(binding, ~w(id binding_revision)) |> Map.put("sha256", Binding.digest(binding))

    {put_in(ctx.design, ["instances", Access.at(0), "bindings", Access.at(0)], pin),
     put_in(ctx.snapshot, [:bindings, {binding["id"], binding["binding_revision"]}], binding)}
  end

  test "study integration rejects unknown assets, ownership collisions and missing integration settings",
       ctx do
    run = fn mission, study ->
      Design.Study.expand!(mission, study, catalog_snapshot: ctx.snapshot)
    end

    study =
      Map.merge(ctx.study, %{
        "spacecraft_designs" => %{"demo-1" => ctx.design},
        "operating_conditions" => %{"demo-1" => ctx.conditions}
      })

    assert_raise ArgumentError, ~r/requires the catalog_snapshot option/, fn ->
      Design.Study.expand!(ctx.mission, study, [])
    end

    assert_raise ArgumentError, ~r/catalog_snapshot requires spacecraft_designs/, fn ->
      run.(ctx.mission, ctx.study)
    end

    assert_raise ArgumentError, ~r/unknown asset/, fn ->
      run.(ctx.mission, Map.put(study, "spacecraft_designs", %{"unknown" => ctx.design}))
    end

    assert_raise ArgumentError, ~r/overlaps authored dry_mass_kg/, fn ->
      run.(ctx.mission, study)
    end

    assert_raise ArgumentError, ~r/overlaps authored payload/, fn ->
      run.(
        update_in(ctx.mission, ["assets", Access.at(0)], &Map.delete(&1, "dry_mass_kg")),
        study
      )
    end

    mission =
      update_in(ctx.mission, ["assets", Access.at(0)], &Map.drop(&1, ~w(payloads dry_mass_kg)))

    assert_raise ArgumentError, ~r/overlaps authored resource/, fn -> run.(mission, study) end

    assert_raise ArgumentError, ~r/integration settings/, fn ->
      run.(mission, Map.delete(study, "resources"))
    end
  end
end
