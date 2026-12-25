defmodule OrbitalWorkbench.MissionsTest do
  use OrbitalWorkbench.DataCase
  alias OrbitalWorkbench.{Catalog, Missions, Workbench, StudyRunner}
  alias OrbitalWorkbench.Catalog.Intent
  alias Orbital.MissionReference.ReferenceMission

  setup do
    Workbench.ensure_examples!()
    parts = Map.new(Catalog.list_components(), &{&1.name, &1.id})
    %{parts: parts, craft: hd(Workbench.list_spacecraft())}
  end

  # A payload spacecraft built from generic parts, varied per test.
  defp build(craft, parts, opts) do
    battery = Map.fetch!(parts, opts[:battery] || "Generic Li-ion pack · 500 Wh")
    wheel = Map.fetch!(parts, opts[:wheel] || "Generic medium wheel · 1 N·m·s")
    panel = Map.fetch!(parts, "Generic deployable panel · 2 m²")

    entries =
      [
        {battery, opts[:battery_count] || 2, nil},
        {panel, 1, %{"normal" => [0, 1, 0]}},
        {panel, 1, %{"normal" => [0, -1, 0]}},
        {Map.fetch!(parts, opts[:payload] || "Generic flat mirror · 400 m²"), 1, nil}
      ] ++ for(axis <- [[1, 0, 0], [0, 1, 0], [0, 0, 1]], do: {wheel, 1, %{"axis" => axis}})

    assembly =
      Intent.empty()
      |> put_in(["bus", "structure_mass_kg"], 150)
      |> update_in(["bus", "thermal", "heat_capacity_j_k"], &(opts[:heat_capacity_j_k] || &1))
      |> Map.put(
        "parts",
        for(
          {{id, qty, placement}, i} <- Enum.with_index(entries),
          do: %{
            "id" => "p#{i}",
            "component_id" => id,
            "quantity" => qty,
            "placement" => placement
          }
        )
      )

    {:ok, copy} = Workbench.save_spacecraft(nil, design_params(craft))
    {:ok, saved} = Catalog.save_assembly(copy, assembly)
    saved
  end

  defp design_params(craft) do
    OrbitalWorkbench.Workbench.Configuration.spacecraft_params(craft.configuration)
    |> Map.new(fn {k, v} -> {to_string(k), to_string(v)} end)
    |> Map.put("name", "Test mirror")
  end

  # One equatorial target passed about 900 s into a 2400 s horizon, so a slew has time to finish.
  defp document(design, fidelity) do
    doc =
      Missions.new_document(design)
      |> put_in(["fleet", Access.at(0), "operating_conditions", "base_load_w"], 20)

    epoch = doc["epoch_s"]
    [req] = doc["requests"]
    [target] = doc["targets"]

    %{
      doc
      | "duration_s" => 2400,
        "fidelity" => fidelity,
        "fleet" => [
          Map.merge(hd(doc["fleet"]), %{"altitude_km" => 600, "ltan_h" => 18, "phase_deg" => -60})
        ],
        "targets" => [%{target | "latitude_deg" => 0}],
        "requests" => [
          %{req | "starts_at_s" => epoch, "ends_at_s" => epoch + 2400, "duration_s" => 40}
        ]
    }
  end

  defp run!(doc) do
    {:ok, study} = Missions.create_study(%{"name" => "Probe", "document" => doc})
    {:ok, run} = Workbench.start_run(study.id)
    on_exit(fn -> File.rm_rf!(Workbench.run_directory(run.id)) end)
    StudyRunner.execute(run)
    done = Workbench.get_run!(run.id)
    assert done.status == "completed", inspect(done.error)
    {done, hd(done.result["stages"])}
  end

  test "camera-only designs compile with camera pointing and no reflector modes", ctx do
    design = build(ctx.craft, ctx.parts, payload: "Generic frame camera")
    doc = document(design, "detailed")
    assert [%{"model" => "imaging"}] = doc["requests"]
    assert {:ok, result} = Missions.compile(doc)
    [asset] = result["mission"]["assets"]
    id = asset["id"]
    assert asset["payloads"]["imaging"]["columns"] == 4096
    assert result["planning"]["attitude"]["assets"][id]["pointing_configurations"]["imaging"]
    path = result["planning"]["path_constraints"]["assets"][id]
    assert path["rules"] == []
    for {_, mode} <- path["modes"], do: refute(Map.has_key?(mode, "optical_behavior"))
    assert ReferenceMission.run!(result["mission"])["activities"]
  end

  test "two fleet groups share a design with independent charge, thermal and optical conditions",
       ctx do
    design = build(ctx.craft, ctx.parts, [])
    doc = document(design, "detailed")
    [first] = doc["fleet"]

    second =
      first
      |> Map.put("id", "second")
      |> update_in(
        ["operating_conditions"],
        &Map.merge(&1, %{
          "initial_wh" => 150,
          "sink_temperature_k" => 270,
          "atmospheric_transmission" => 0.5
        })
      )

    {:ok, result} = Missions.compile(%{doc | "fleet" => [first, second]})
    [a, b] = result["mission"]["assets"]
    assert a["dry_mass_kg"] == b["dry_mass_kg"]
    assert a["payloads"]["illumination"]["atmospheric_transmission"] == 0.8
    assert b["payloads"]["illumination"]["atmospheric_transmission"] == 0.5

    models =
      Map.new(
        result["planning"]["resources"]["assets"]["second"],
        &{&1["model"], &1["configuration"]}
      )

    assert models["battery"]["initial_wh"] == 150
    assert models["thermal"]["sink_temperature_k"] == 270
    refute Map.has_key?(design.configuration, "altitude_km")
    refute Map.has_key?(design.assembly["bus"]["thermal"], "sink_temperature_k")
  end

  test "a converted illumination study compiles to the same manifest and schedule", %{
    craft: craft
  } do
    template = Workbench.template("reference_illumination")
    {:ok, compiled} = Missions.compile(Missions.from_manifest(template, craft.id))
    mission = compiled["mission"]

    assert mission["assets"] == template["assets"]

    for {ours, theirs} <- Enum.zip(mission["requests"], template["requests"]),
        do: assert(Map.take(ours, Map.keys(theirs)) == theirs)

    activities = fn m -> ReferenceMission.run!(m)["activities"] end
    assert activities.(mission) == activities.(template)
    assert compiled["planning"] == nil

    legacy = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    assert {:ok, converted} = Missions.convert_study(legacy, craft.id)
    assert converted.kind == "mission"
  end

  test "new run inputs follow catalog edits while captured inputs stay unchanged", %{
    craft: craft,
    parts: parts
  } do
    design = build(craft, parts, [])
    mirror_id = parts["Generic flat mirror · 400 m²"]
    battery_id = parts["Generic Li-ion pack · 500 Wh"]
    {:ok, mirror} = Catalog.duplicate_component(mirror_id)
    {:ok, battery} = Catalog.duplicate_component(battery_id)
    replacements = %{mirror_id => mirror.id, battery_id => battery.id}

    assembly =
      update_in(design.assembly, ["parts"], fn lines ->
        Enum.map(lines, fn line ->
          Map.update!(line, "component_id", &Map.get(replacements, &1, &1))
        end)
      end)

    {:ok, design} = Catalog.save_assembly(design, assembly)

    studies =
      for fidelity <- ["geometric", "detailed"] do
        {:ok, study} = Missions.create_study(%{"document" => document(design, fidelity)})
        {:ok, captured} = Missions.run_inputs(study)
        {study, captured}
      end

    {:ok, _} =
      Catalog.update_component(mirror.id, %{
        "record" =>
          mirror.record
          |> put_in(["facts", "mirror_area_m2", "value"], 40)
          |> put_in(["facts", "max_tracking_rate_deg_s", "value"], 0.25)
          |> put_in(["facts", "mass_kg", "value"], 6)
      })

    {:ok, _} =
      Catalog.update_component(battery.id, %{
        "record" => put_in(battery.record, ["facts", "capacity_wh", "value"], 100)
      })

    for {study, captured} <- studies do
      {:ok, current} = Missions.run_inputs(study)
      [asset] = current["mission"]["assets"]
      assert asset["payloads"]["illumination"]["mirror_area_m2"] == 40
      assert_in_delta asset["resource_budgets"]["energy_wh"], 160, 1.0e-9

      assert current["designs"][design.id]["configuration"]["payloads"] ==
               OrbitalWorkbench.Missions.Conditions.hardware(asset)["payloads"]

      assert asset["dry_mass_kg"] ==
               current["designs"][design.id]["compiled"]["budgets"]["mass_kg"]

      assert asset["dry_mass_kg"] < hd(captured["mission"]["assets"])["dry_mass_kg"]

      rendered =
        OrbitalWorkbenchWeb.WorkbenchJSON.spacecraft(Workbench.get_spacecraft!(design.id))

      assert rendered.params["mirror_area_m2"] == 40
      assert rendered.agility["max_rate_deg_s"] == 2

      assert hd(captured["mission"]["assets"])["payloads"]["illumination"]["mirror_area_m2"] ==
               400

      assert_in_delta hd(captured["mission"]["assets"])["resource_budgets"]["energy_wh"],
                      800,
                      1.0e-9

      assert Workbench.get_study!(study.id).configuration == study.configuration

      if current["planning"] do
        [attitude] = Map.values(current["planning"]["attitude"]["assets"])
        assert attitude["max_rate_deg_s"] == 2
        [models] = Map.values(current["planning"]["resources"]["assets"])
        battery_model = Enum.find(models, &(&1["model"] == "battery"))
        assert battery_model["configuration"]["capacity_wh"] == 200
      end
    end
  end

  test "removed parts cannot supply payloads or an old energy budget", %{
    craft: craft,
    parts: parts
  } do
    design = build(craft, parts, [])
    doc = document(design, "geometric")
    {:ok, study} = Missions.create_study(%{"document" => doc})
    battery_id = parts["Generic Li-ion pack · 500 Wh"]

    no_battery =
      update_in(
        design.assembly,
        ["parts"],
        &Enum.reject(&1, fn p -> p["component_id"] == battery_id end)
      )

    {:ok, design} = Catalog.save_assembly(design, no_battery)
    assert design.configuration["resource_budgets"]["energy_wh"] == 0
    assert {:error, message} = Missions.run_inputs(study)
    assert message =~ "requires a battery"
    panel_id = parts["Generic deployable panel · 2 m²"]

    {:ok, design} =
      Catalog.save_assembly(
        design,
        update_in(
          no_battery,
          ["parts"],
          &Enum.reject(&1, fn p -> p["component_id"] == panel_id end)
        )
      )

    {:ok, inputs} = Missions.run_inputs(study)
    assert hd(inputs["mission"]["assets"])["resource_budgets"]["energy_wh"] == 0

    mirror_id = parts["Generic flat mirror · 400 m²"]

    no_mirror =
      update_in(
        design.assembly,
        ["parts"],
        &Enum.reject(&1, fn p -> p["component_id"] == mirror_id end)
      )

    {:ok, design} = Catalog.save_assembly(design, no_mirror)
    assert design.configuration["payloads"] == %{}
    assert {:error, message} = Missions.run_inputs(study)
    assert message =~ "payloads must be a nonempty object"
  end

  test "documents are checked with messages a planner can act on", %{craft: craft} do
    doc = Missions.new_document(craft)
    assert Missions.validate(doc) == :ok

    assert {:error, msg} =
             Missions.validate(%{
               doc
               | "requests" => [%{hd(doc["requests"]) | "target" => "nowhere"}]
             })

    assert msg =~ "isn't in this mission"

    assert {:error, msg} =
             Missions.validate(%{doc | "fleet" => [%{hd(doc["fleet"]) | "count" => 101}]})

    assert msg =~ "at most 100"

    [req] = doc["requests"]
    early = %{req | "starts_at_s" => doc["epoch_s"] - 60}
    assert {:error, msg} = Missions.validate(%{doc | "requests" => [early]})
    assert msg =~ "within the planning horizon"

    late = %{
      req
      | "starts_at_s" => doc["epoch_s"] + doc["duration_s"] - 10,
        "ends_at_s" => doc["epoch_s"] + doc["duration_s"] + 600
    }

    assert {:error, msg} = Missions.validate(%{doc | "requests" => [late]})
    assert msg =~ "within the planning horizon"

    bad_station = %{"id" => "north", "latitude_deg" => 95, "longitude_deg" => 0}
    assert {:error, msg} = Missions.validate(Map.put(doc, "stations", [bad_station]))
    assert msg =~ "Ground station north"

    # A window that runs past a shortened horizon is clipped rather than rejected.
    {:ok, compiled} = Missions.compile(%{doc | "duration_s" => 3000})
    horizon_end = doc["epoch_s"] + 3000
    assert [%{"ends_at_s" => ^horizon_end}] = compiled["mission"]["requests"]

    assert {:error, msg} =
             Missions.compile(%{
               doc
               | "fleet" => [%{hd(doc["fleet"]) | "design_id" => Ecto.UUID.generate()}]
             })

    assert msg =~ "no longer exists"
    assert {:error, msg} = Missions.compile(%{doc | "fidelity" => "detailed"})
    assert msg =~ "built from parts"
  end

  test "each run finds contact windows between every spacecraft and ground station", %{
    craft: craft
  } do
    doc = Missions.new_document(craft)
    [target] = doc["targets"]

    # One station under the service pass, one on the far side of the Earth.
    stations = [
      %{
        "id" => "under-pass",
        "name" => "under-pass",
        "latitude_deg" => target["latitude_deg"],
        "longitude_deg" => target["longitude_deg"],
        "altitude_km" => 0,
        "minimum_elevation_deg" => 5
      },
      %{
        "id" => "antipode",
        "name" => "antipode",
        "latitude_deg" => -target["latitude_deg"],
        "longitude_deg" => target["longitude_deg"] + 180,
        "altitude_km" => 0,
        "minimum_elevation_deg" => 5
      }
    ]

    # Commanding off: this test is about the contacts themselves (see the uplink test below).
    {run, _stage} = run!(doc |> Map.put("stations", stations) |> Map.put("commanding", nil))
    # Neither documents its uplink, so the run records that planning assumed both could.
    assert run.inputs["stations"] ==
             Enum.map(stations, &Map.put(&1, "uplink_basis", "assumed_can_uplink"))

    assert run.result["commanding"] == nil

    contacts = Enum.filter(run.result["events"]["events"], &(&1["type"] == "station_contact"))
    under = Enum.filter(contacts, &(&1["station"] == "under-pass"))
    assert under != []

    assert Enum.all?(
             contacts,
             &(&1["end"] > &1["start"] and &1["asset"] == hd(doc["fleet"])["id"])
           )

    # The scheduled service happens while the station under it is in contact.
    [act] = hd(run.result["stages"])["activities"]

    assert Enum.any?(
             under,
             &(&1["start"] <= act["starts_at_s"] and act["ends_at_s"] <= &1["end"])
           )

    type = Enum.find(run.result["events"]["types"], &(&1["id"] == "station_contact"))
    assert type["status"] == "complete"
  end

  test "services wait for a ground station pass that can carry their command", %{craft: craft} do
    # Keep the first geometric slot bright enough for the command timing case.
    doc =
      document(craft, "geometric")
      |> put_in(
        ["requests", Access.at(0), "parameters", "site_service", "target", "value"],
        0.00001
      )

    [req] = doc["requests"]

    # Where the spacecraft is 600 s before its service, from a run without stations.
    {first, stage} = run!(doc)
    [act] = stage["activities"]
    %{"points" => points} = hd(first.result["tracks"])
    p = Enum.min_by(points, &abs(&1["t"] - (act["starts_at_s"] - 600)))

    station = %{
      "id" => "upstream",
      "name" => "upstream",
      "latitude_deg" => p["lat"],
      "longitude_deg" => p["lon"],
      "altitude_km" => 0,
      "minimum_elevation_deg" => 5
    }

    commanding = %{"routing" => "direct", "lead_time_s" => 60, "minimum_contact_s" => 30}
    doc = Map.merge(doc, %{"stations" => [station], "commanding" => commanding})

    {run, stage} = run!(doc)
    [pass] = Enum.filter(run.result["commanding"]["passes"], &(&1["status"] == "allocated"))
    assert pass["station"] == "upstream" and pass["end"] < act["starts_at_s"]
    [served] = stage["activities"]
    assert served["starts_at_s"] >= pass["end"] + 60

    assert [%{"request_id" => id, "deadline_s" => deadline}] =
             run.result["commanding"]["requirements"]

    assert id == req["id"] and deadline == req["ends_at_s"] - 40 - 60

    # Booked after that pass started: nothing can carry the command in time.
    late = put_in(doc, ["requests", Access.at(0), "booked_at_s"], pass["start"] + 1)
    {_run, stage} = run!(late)
    assert stage["activities"] == []
    [analysis] = stage["analyses"]
    assert analysis["status"] == "no_command_delivery_opportunity"
    assert analysis["command"]["reason"] == "no_eligible_command_contact"

    # A design that can't serve during a pass has every pass to its spacecraft block service.
    asset = hd(doc["fleet"])["id"]
    assert run.inputs["fleet_assets"] == [%{"id" => asset, "design_id" => craft.id}]
    assert run.result["commanding"]["blocking_asset_ids"] == []

    blocking =
      put_in(run.inputs, ["designs", craft.id, "assembly"], %{
        "bus" => %{"serve_during_uplink" => false}
      })

    assert {:ok, %{"service_blocking_asset_ids" => [^asset]}} =
             OrbitalWorkbench.Missions.Commanding.delivery(blocking, [])

    # A receive-only station counts for coverage but its passes carry no commands.
    receive_only = put_in(run.inputs, ["stations", Access.at(0), "uplink"], false)
    window = %{asset: asset, station: "upstream", start: 1.0, end: 100.0, clipped: false}

    assert {:ok, %{"contacts" => []}} =
             OrbitalWorkbench.Missions.Commanding.delivery(receive_only, [window])

    assert {:ok, %{"contacts" => [_]}} =
             OrbitalWorkbench.Missions.Commanding.delivery(run.inputs, [window])

    assert {:error, _} =
             Missions.validate(put_in(doc, ["stations", Access.at(0), "uplink"], "maybe"))

    # A request that doesn't need an uplink is served anyway.
    {_run, stage} = run!(put_in(late, ["requests", Access.at(0), "needs_uplink"], false))
    assert length(stage["activities"]) == 1

    assert {:error, _} =
             Missions.validate(
               put_in(doc, ["requests", Access.at(0), "booked_at_s"], req["ends_at_s"])
             )

    assert {:error, _} = Missions.validate(put_in(doc, ["commanding", "minimum_contact_s"], 0))
  end

  @tag timeout: 180_000
  test "detailed fidelity plans slews and resources from the design's parts", %{
    craft: craft,
    parts: parts
  } do
    design = build(craft, parts, [])
    assert Missions.default_fidelity(design) == "detailed"
    {run, stage} = run!(document(design, "detailed"))

    assert run.inputs["planning"]["attitude"]["assets"]
           |> Map.values()
           |> hd()
           |> Map.fetch!("max_rate_deg_s") > 1

    assert run.inputs["designs"][design.id]["compiled"]["resource_models"] != []
    assert [activity] = stage["activities"]
    assert activity["request_id"] == "#{hd(document(design, "detailed")["requests"])["id"]}"
    assert stage["planning_status"] != nil

    # Small wheels can't slew to the target in time; the same pass goes unserved.
    slow = build(craft, parts, wheel: "Generic small wheel · 0.05 N·m·s")
    {_, stage} = run!(document(slow, "detailed"))
    assert stage["activities"] == []
    assert [%{"status" => "unfulfilled"}] = stage["requests"]
  end

  @tag timeout: 180_000
  test "a battery too small for the payload's draw removes the service", %{
    craft: craft,
    parts: parts
  } do
    # 10 kW for 40 s is about 111 Wh: within two 500 Wh packs, beyond one 100 Wh pack's reserve.
    # A large thermal mass keeps that heat from deciding the outcome, so only the battery differs.
    hot = [heat_capacity_j_k: 1.0e6]

    hot_doc = fn design ->
      document(design, "detailed")
      |> put_in(["fleet", Access.at(0), "operating_conditions", "payload_w"], 10000)
    end

    # With the default 5 kJ/K node the same draw overheats the bus, which is also a lost service.
    {_, stage} = run!(hot_doc.(build(craft, parts, [])))
    assert stage["activities"] == []

    big = build(craft, parts, hot)
    {_, stage} = run!(hot_doc.(big))
    assert length(stage["activities"]) == 1

    small =
      build(craft, parts, hot ++ [battery: "Generic Li-ion pack · 100 Wh", battery_count: 1])

    {_, stage} = run!(hot_doc.(small))
    assert stage["activities"] == []
    assert [%{"status" => "unfulfilled"}] = stage["requests"]
  end

  test "installed assets and evidence match direct compilation, instantiation and study expansion",
       ctx do
    alias Orbital.MissionReference.Design
    alias OrbitalWorkbench.Catalog.Store
    alias Orbital.Artifact.Encoding
    snapshot = Store.snapshot(Catalog.components_map())

    for name <- ["Generic flat mirror · 400 m²", "Generic frame camera"] do
      craft = build(ctx.craft, ctx.parts, payload: name)

      doc =
        document(craft, "detailed")
        |> put_in(["fleet", Access.at(0), "operating_conditions", "base_load_w"], 0)
        |> put_in(["fleet", Access.at(0), "operating_conditions", "max_depth_of_discharge"], 0.65)

      {:ok, result} = Missions.compile(doc)
      [asset] = result["mission"]["assets"]
      id = asset["id"]
      provenance = result["design_provenance"][id]
      design = provenance["design"]
      conditions = provenance["conditions"]
      {:ok, c} = Design.compile(design, snapshot)
      {:ok, study} = Design.instantiate(c, conditions)
      rows = result["planning"]["resources"]["assets"][id]
      assert asset["resource_budgets"]["energy_wh"] == 650

      for {actual, expected} <- [
            {rows, study.hardware["resources"]},
            {asset["payloads"], study.hardware["payloads"]},
            {asset["dry_mass_kg"], study.dry_mass_kg},
            {provenance["evidence"]["mass_budget"], c.mass_budget},
            {provenance["evidence"]["fidelity"], c.fidelity},
            {provenance["evidence"]["study_binding"], study.evidence}
          ] do
        assert Encoding.canonical_json(actual) == Encoding.canonical_json(expected)
      end

      study_input =
        result["planning"]
        |> put_in(~w(resources assets), %{})
        |> update_in(["path_constraints", "assets", id, "modes"], fn modes ->
          Map.new(modes, fn {k, v} -> {k, Map.delete(v, "power_load_w")} end)
        end)
        |> Map.merge(%{
          "spacecraft_designs" => %{id => design},
          "operating_conditions" => %{id => conditions}
        })

      manifest = Map.put(result["mission"], "assets", [Map.drop(asset, ~w(payloads dry_mass_kg))])

      {expanded, planning, _} =
        Design.Study.expand!(manifest, study_input, catalog_snapshot: snapshot)

      assert expanded == result["mission"]
      assert planning == result["planning"]
    end
  end
end
