defmodule Orbital.MissionReference.DesignConditionsTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Encoding
  alias Orbital.Components.Catalog
  alias Orbital.MissionReference.Design
  alias Orbital.MissionReference.Attitude.Reference

  defp example(name),
    do:
      Application.app_dir(:orbital_components, "priv/examples/#{name}.json")
      |> File.read!()
      |> JSON.decode!()

  setup_all do
    snapshot = Catalog.load!()
    design = example("conditioned_spacecraft_design")
    {:ok, compiled} = Design.compile(design, snapshot)

    %{
      snapshot: snapshot,
      design: design,
      compiled: compiled,
      conditions: example("conditioned_spacecraft_conditions")
    }
  end

  test "the same hardware can fly two studies with different battery traces", ctx do
    load = fn file ->
      Application.app_dir(
        :orbital_mission_reference,
        "priv/studies/reflect_like_assessment_#{file}.json"
      )
      |> File.read!()
      |> JSON.decode!()
    end

    mission =
      update_in(
        load.("reference"),
        ["assets", Access.at(0)],
        &Map.drop(&1, ~w(payloads dry_mass_kg))
      )

    study =
      load.("planning")
      |> update_in(["resources", "assets"], &Map.delete(&1, "demo-1"))
      |> Map.put("spacecraft_designs", %{"demo-1" => ctx.design})

    [a, b] =
      for charge <- [12, 35] do
        doc = put_in(ctx.conditions, ["initial_state", "initial_wh", "value"], charge)

        run =
          Reference.run!(mission, Map.put(study, "operating_conditions", %{"demo-1" => doc}),
            catalog_snapshot: ctx.snapshot
          )

        {run["design_provenance"]["demo-1"],
         run["attitude_planning"]["resource_feasibility"]["assets"]["demo-1"]}
      end

    {left, trace_a} = a
    {right, trace_b} = b

    for key <- ~w(compilation sha256 fidelity_sha256 mass_budget),
        do: assert(left[key] == right[key])

    refute left["conditions_sha256"] == right["conditions_sha256"]
    refute trace_a == trace_b
    reserve = left["study_binding"]["provenance"]["$.resources[0].configuration.reserve_wh"]
    assert reserve["condition"]["subtree_path"] == "$.policy.max_depth_of_discharge.value"

    assert reserve["derived"] == %{
             "rule" => "capacity_times_retained_fraction",
             "hardware_path" => "$.resources[0].configuration.capacity_wh"
           }

    assert left["compilation"]["provenance"][reserve["derived"]["hardware_path"]]["derived"][
             "rule"
           ] == "sum_installed_energy_wh"

    assert left["compilation"]["mass_budget_sha256"] ==
             Encoding.content_digest(left["mass_budget"])

    assert left["study_binding"]["provenance"][
             "$.resources[0].configuration.phase_load_w.activity"
           ]["condition"]["subtree_path"] == "$.loads.phase_load_w.value.activity"
  end

  test "catalog duty assignments drive the same battery replay as hand-computed mode totals",
       ctx do
    alias Orbital.MissionReference.ReferenceMission
    design = example("rated_spacecraft_design")
    doc = example("rated_spacecraft_conditions")

    mission =
      ReferenceMission.load!("priv/studies/reflect_like_assessment_reference.json")
      |> update_in(["assets", Access.at(0)], &Map.drop(&1, ~w(payloads dry_mass_kg)))

    study =
      ReferenceMission.load!("priv/studies/reflect_like_assessment_planning.json")
      |> update_in(["resources", "assets"], &Map.delete(&1, "demo-1"))
      |> Map.merge(%{
        "spacecraft_designs" => %{"demo-1" => design},
        "operating_conditions" => %{"demo-1" => doc}
      })

    path = ["path_constraints", "assets", "demo-1", "modes"]

    assert_raise ArgumentError, ~r/overlaps authored power_load_w/, fn ->
      Design.Study.expand!(mission, study, catalog_snapshot: ctx.snapshot)
    end

    study =
      update_in(study, path, &Map.new(&1, fn {k, p} -> {k, Map.delete(p, "power_load_w")} end))

    assert_raise ArgumentError, ~r/cover declared modes/, fn ->
      Design.Study.expand!(mission, update_in(study, path, &Map.delete(&1, "standby")),
        catalog_snapshot: ctx.snapshot
      )
    end

    {expanded_mission, expanded, refs} =
      Design.Study.expand!(mission, study, catalog_snapshot: ctx.snapshot)

    totals = %{"standby" => 5, "maneuver" => 14, "reflecting" => 30}
    modes = get_in(expanded, path)
    assert Map.new(modes, fn {mode, p} -> {mode, p["power_load_w"]} end) == totals
    binding = refs["demo-1"]["study_binding"]
    terms = binding["mode_loads"]["modes"]["reflecting"]["terms"]
    assert Enum.find(terms, &(&1["state"] == "transmit"))["contribution_w"] == 7
    assert "mirror" in binding["mode_loads"]["unbound_instances"]
    assert [panel | _] = binding["panel_ratings"]
    assert panel["factors"]["packing"]["factor"] == 0.85

    authored =
      put_in(
        expanded,
        path,
        Map.new(get_in(study, path), fn {k, p} -> {k, Map.put(p, "power_load_w", totals[k])} end)
      )

    expected = Reference.run!(expanded_mission, authored)
    actual = Reference.run!(mission, study, catalog_snapshot: ctx.snapshot)
    assert actual["attitude_planning"] == expected["attitude_planning"]
    assert actual["activities"] == expected["activities"]
  end

  test "array installation factors are sourced once and must lie outside the panel measurement",
       ctx do
    design = example("rated_spacecraft_design")
    doc = example("rated_spacecraft_conditions")

    factor = %{
      "value" => 0.95,
      "unit" => "1",
      "source" => %{"transcription" => "assumed", "basis" => "Installed harness efficiency"}
    }

    with_harness = put_in(design, ["parameters", "array_wiring"], factor)
    assert {:ok, c} = Design.compile(with_harness, ctx.snapshot)
    assert {:ok, result} = Design.instantiate(c, doc)

    assert_in_delta hd(result.evidence["panel_ratings"])["effective_area_m2"],
                    0.44190327357 * 0.95,
                    1.0e-12

    origin =
      c.evidence["provenance"]["$.resources[0].configuration.generation.panels[0].rating.wiring"]

    assert origin["parameter"]["name"] == "array_wiring"

    for variant <- ["bound", "included"] do
      {design, snapshot} = panel_with_wiring(with_harness, ctx.snapshot, variant)

      assert {:error, [%{"path" => "$.parameters.array_wiring"}]} =
               Design.compile(design, snapshot)

      assert {:ok, compiled} =
               Design.compile(
                 update_in(design, ["parameters"], &Map.delete(&1, "array_wiring")),
                 snapshot
               )

      assert {:ok, result} = Design.instantiate(compiled, doc)
      rule = hd(result.evidence["panel_ratings"])["factors"]["wiring"]["rule"]
      assert rule == if(variant == "bound", do: "hardware_factor", else: "included_in_efficiency")
    end
  end

  defp panel_with_wiring(design, snapshot, variant) do
    alias Orbital.Components.{Binding, Record}
    key = {"example.panel", "2"}
    record = snapshot.records[key]

    record =
      if variant == "bound" do
        put_in(record, ["facts", "wiring"], %{record["facts"]["packing"] | "property" => "wiring"})
      else
        record
        |> put_in(["facts", "efficiency", "conditions", "basis", "text"], "assembly")
        |> put_in(
          ["facts", "efficiency", "conditions", "included", "text"],
          "wiring, mismatch, wiring"
        )
      end

    snapshot = put_in(snapshot.records[key], record)
    path = ["instances", Access.filter(&(&1["id"] == "panel")), "bindings"]
    [pins] = get_in(design, path)

    {pins, snapshot} =
      Enum.map_reduce(pins, snapshot, fn pin, snap ->
        k = {pin["id"], pin["binding_revision"]}
        b = put_in(snap.bindings[k], ["component", "sha256"], Record.digest(record))

        b =
          cond do
            pin["id"] != "example.panel_rating" ->
              b

            variant == "bound" ->
              put_in(b, ["parameters", "wiring"], %{
                "fact" => "wiring",
                "statistic" => "value",
                "unit" => "1"
              })

            true ->
              b
              |> put_in(["model", "variant"], "rated_assembly_v2")
              |> update_in(["parameters"], &Map.delete(&1, "packing"))
          end

        {%{pin | "sha256" => Binding.digest(b)}, put_in(snap.bindings[k], b)}
      end)

    {put_in(design, path, pins), snapshot}
  end

  test "each mode must account for every installed equipment unit", ctx do
    {:ok, c} = Design.compile(example("rated_spacecraft_design"), ctx.snapshot)
    doc = example("rated_spacecraft_conditions")
    path = ["loads", "mode_equipment_states", "value", "standby"]
    terms = get_in(doc, path)

    for bad <- [
          Map.delete(terms, "wheels"),
          Map.put(terms, "extra", []),
          put_in(terms, ["wheels", Access.at(0), "units"], 4),
          put_in(terms, ["wheels", Access.at(0), "units"], 1.5),
          put_in(terms, ["wheels", Access.at(0), "fraction"], 1.1),
          put_in(terms, ["wheels", Access.at(0), "fraction"], 0.5),
          put_in(terms, ["wheels", Access.at(0), "state"], "missing")
        ] do
      assert {:error, [issue]} = Design.instantiate(c, put_in(doc, path, bad))
      assert String.starts_with?(issue["path"], "$.loads.mode_equipment_states.value.standby")
    end
  end

  test "condition conflicts identify kind and original input path", ctx do
    value = ctx.conditions["initial_state"]["initial_wh"]

    for {doc, kind, path} <- [
          {put_in(ctx.conditions, ["loads", "initial_wh"], value), "duplicate_condition",
           "$.loads.initial_wh"},
          {put_in(ctx.conditions, ["loads", "max_charge_terminal_w"], value),
           "condition_shadows_hardware", "$.loads.max_charge_terminal_w"},
          {put_in(ctx.conditions, ["policy", "reserve_wh"], value), "conflicting_conditions",
           "$.policy.reserve_wh"},
          {put_in(ctx.conditions, ["loads", "unrecognized"], value), "unknown_condition",
           "$.loads.unrecognized"},
          {update_in(ctx.conditions, ["initial_state"], &Map.delete(&1, "initial_wh")),
           "missing_condition", "$.initial_state.initial_wh"}
        ] do
      assert {:error, issues} = Design.instantiate(ctx.compiled, doc)
      assert Enum.any?(issues, &match?(%{"path" => ^path, "kind" => ^kind}, &1))
    end

    assert {:error, [%{"kind" => "condition_in_design", "path" => "$.parameters.initial_wh"}]} =
             Design.compile(put_in(ctx.design, ["parameters", "initial_wh"], value), ctx.snapshot)
  end

  test "envelope evidence compares measured temperatures and includes derived-fact ancestors",
       ctx do
    {:ok, case_a} = Design.instantiate(ctx.compiled, ctx.conditions)
    assert case_a.evidence["temperature_findings"] == [%{"kind" => "no_study_envelope"}]

    p = %{
      "value" => %{"min" => 250, "max" => 270},
      "unit" => "K",
      "source" => ctx.conditions["policy"]["max_depth_of_discharge"]["source"]
    }

    doc = Map.put(ctx.conditions, "envelope", %{"equipment_temperature_k" => p})
    {:ok, case_b} = Design.instantiate(ctx.compiled, doc)
    findings = case_b.evidence["temperature_findings"]

    assert Enum.any?(
             findings,
             &(&1["measurement_k"] == 298.15 and &1["kind"] == "measurement_outside_study_range")
           )

    assert Enum.any?(
             findings,
             &(&1["fact"] == "rated_charge" and
                 &1["kind"] == "measurement_temperature_unavailable")
           )
  end

  test "designed recorder rejects authored storage operations and validates allocation context",
       ctx do
    d = example("recorder_spacecraft_design")
    conditions = example("recorder_spacecraft_conditions")

    study = %{
      "spacecraft_designs" => %{"rec" => d},
      "operating_conditions" => %{"rec" => conditions},
      "data_storage_operations" => %{"rec" => %{}}
    }

    assert_raise ArgumentError, ~r/overlaps/, fn ->
      Design.Study.expand!(%{"assets" => [%{"id" => "rec"}]}, study,
        catalog_snapshot: ctx.snapshot
      )
    end

    wrapper = %{
      "epoch_origin" => "J2000",
      "time_scale" => "utc",
      "source" => "Allocated contacts",
      "contacts" => [%{"spacecraft_id" => "wrong"}]
    }

    conditions =
      put_in(conditions, ["loads", "allocated_passes"], %{
        "value" => wrapper,
        "source" => %{"transcription" => "assumed", "basis" => "Allocated pass fixture"}
      })

    {:ok, c} = Design.compile(d, ctx.snapshot)

    assert {:error, [%{"message" => "pass spacecraft mismatch"}]} =
             Design.instantiate(c, conditions, asset: "rec", time_scale: "utc")
  end
end
