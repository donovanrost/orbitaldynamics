defmodule Orbital.Bench.PlanValidation.HardwareTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.IndependentPlanFixture, as: F
  alias Orbital.MissionReference.PlanRevision.Reference
  alias Orbital.MissionVerification.PlanValidation.{Checker, Operations, Battery}
  alias Orbital.MissionAnalysis.Resource.Battery, as: Producer

  defp scenario(prefix, energy) do
    {mission, study, script} = F.inputs()

    load = fn app, path ->
      app |> Application.app_dir(path) |> File.read!() |> Orbital.Components.Catalog.decode!()
    end

    design =
      load.(:orbital_components, "priv/examples/#{prefix}spacecraft_design.json")
      |> update_in(["instances"], &Enum.reject(&1, fn i -> i["id"] == "wheels" end))
      |> update_in(
        ["parameters"],
        &Map.drop(
          &1,
          ~w(inertia_tensor_kg_m2 max_unload_torque_body_nm heat_capacity_j_k conductance_w_k minimum_temperature_k maximum_temperature_k)
        )
      )

    conditions =
      load.(:orbital_components, "priv/examples/#{prefix}spacecraft_conditions.json")
      |> update_in(["initial_state"], &Map.take(&1, ["initial_wh"]))
      |> update_in(["loads"], &Map.delete(&1, "phase_heat_w"))
      |> update_in(
        ["environment"],
        &Map.drop(&1, ~w(disturbance_torque_body_nm sink_temperature_k))
      )
      |> update_in(["policy"], &Map.delete(&1, "unload_modes"))
      |> put_in(["initial_state", "initial_wh", "value"], energy)

    mission =
      mission |> update_in(["assets", Access.at(0)], &Map.drop(&1, ~w(payloads dry_mass_kg)))

    study =
      study
      |> put_in(["resources", "assets"], %{})
      |> put_in(
        ["path_constraints", "assets", "demo-3", "modes", "reflecting", "power_load_w"],
        30
      )
      |> Map.put("spacecraft_designs", %{"demo-3" => design})
      |> Map.put("operating_conditions", %{"demo-3" => conditions})

    recorder =
      load.(:orbital_components, "priv/examples/recorder_spacecraft_design.json")["instances"]

    study = update_in(study, ["spacecraft_designs", "demo-3", "instances"], &(&1 ++ recorder))

    study =
      update_in(study, ["path_constraints", "assets", "demo-3", "modes"], fn modes ->
        Map.new(modes, fn {k, v} ->
          {k, Map.put(v, "data_rate_bit_s", if(k == "reflecting", do: 10, else: 0))}
        end)
      end)

    opts = [catalog_snapshot: Orbital.Components.Catalog.snapshot!()]

    script =
      script
      |> put_in(["steps", Access.at(0), "change", "protect_request_ids"], ["late-1"])
      |> put_in(["steps", Access.at(1), "not_executed_request_ids"], ["early-3"])

    {mission, study, script, opts}
  end

  setup_all do
    {mission, study, script, opts} = scenario("conditioned_", 80)
    ctx = F.run(mission, study, script, opts)
    {:ok, Map.put(ctx, :baseline, ctx.snapshots["baseline_snapshot.json"])}
  end

  test "catalog network replays against the independent hardware and thermal checks" do
    {mission, study, _, opts} = scenario("", 40)

    load = fn name ->
      Application.app_dir(:orbital_components, "priv/examples/network_" <> name <> ".json")
      |> File.read!()
      |> Orbital.Components.Catalog.decode!()
    end

    design =
      load.("design")
      |> update_in(["instances"], &Enum.reject(&1, fn unit -> unit["id"] == "wheels" end))
      |> update_in(
        ["parameters"],
        &Map.drop(&1, ~w(inertia_tensor_kg_m2 max_unload_torque_body_nm))
      )

    conditions =
      load.("conditions")
      |> update_in(["initial_state"], &Map.delete(&1, "initial_momentum_nms"))
      |> update_in(["environment"], &Map.delete(&1, "disturbance_torque_body_nm"))
      |> update_in(["policy"], &Map.delete(&1, "unload_modes"))

    study =
      study
      |> put_in(~w(spacecraft_designs demo-3), design)
      |> put_in(~w(operating_conditions demo-3), conditions)
      |> update_in(~w(path_constraints assets demo-3 modes), fn modes ->
        Map.new(modes, fn {name, params} ->
          {name,
           Map.merge(params, %{
             "network_heat_w" => %{},
             "network_rejection_w_k" => %{},
             "network_operating" => ["mirror"]
           })}
        end)
      end)

    snapshot = Reference.create!(mission, study, opts)
    checked = Checker.snapshot(snapshot)
    assert checked["status"] == "passed", inspect(checked["issues"])
  end

  test "independent reconstruction of pinned drive power rejects changed articulation" do
    {mission, study, _, opts} = scenario("", 40)

    drive =
      Application.app_dir(:orbital_components, "priv/examples/drive_instance.json")
      |> File.read!()
      |> Orbital.Components.Catalog.decode!()

    study =
      update_in(study, ~w(spacecraft_designs demo-3 instances), fn instances ->
        Enum.map(instances, fn
          %{"id" => "panel"} = p -> put_in(p, ["mounting", Access.at(0), "drive"], "motor")
          p -> p
        end) ++ [drive]
      end)

    snapshot = Reference.create!(mission, study, opts)
    checked = Checker.snapshot(snapshot)
    assert checked["status"] == "passed", inspect(checked["issues"])

    path =
      ~w(payload report attitude_planning resource_feasibility assets demo-3 models) ++
        [
          Access.at(0),
          "levels",
          Access.at(0),
          "samples",
          Access.at(1),
          "metrics",
          "generation_evidence",
          "panels",
          Access.at(0),
          "drive",
          "angles_deg",
          Access.at(0)
        ]

    bad = update_in(snapshot, path, &(&1 + 1)) |> F.rehash()
    assert Enum.any?(Checker.snapshot(bad)["issues"], &(&1["code"] == "battery_metrics"))
  end

  test "unconditioned panel power is checked against the saved observations" do
    {mission, study, _, opts} = scenario("", 40)
    snapshot = Reference.create!(mission, study, opts)
    checked = Checker.snapshot(snapshot)
    assert checked["status"] == "passed"

    assert checked["expected_battery"]["demo-3"]["battery"]["generation_basis"] ==
             "saved_evidence"
  end

  test "rehashed rating evidence cannot replace independent panel factors", %{baseline: s} do
    rating = ~w(payload report design_provenance demo-3 study_binding panel_ratings)

    assumptions =
      ~w(payload report attitude_planning resource_feasibility assets demo-3 models) ++
        [Access.at(0)] ++ ~w(assumptions generation_assumptions panel_ratings)

    changed =
      update_in(
        get_in(s, rating),
        [Access.at(0), "factors", "temperature", "factor"],
        &(&1 + 0.001)
      )

    bad = s |> put_in(rating, changed) |> put_in(assumptions, changed)
    digest = Checker.digest(bad["payload"]["report"]["design_provenance"])
    bad = put_in(bad, ~w(payload inputs hardware provenance_sha256), digest) |> F.rehash()
    assert_raise ArgumentError, ~r/compilation or provenance/, fn -> Reference.source!(bad) end
    assert [%{"code" => "hardware_binding", "message" => why}] = Checker.snapshot(bad)["issues"]
    assert why =~ "solar ratings"
  end

  test "an existing spacecraft without the requested payload cannot take ownership", %{
    baseline: s
  } do
    owner = %{
      "id" => "demo-2",
      "resource_budgets" => hd(s["payload"]["inputs"]["mission"]["assets"])["resource_budgets"]
    }

    mixed =
      s
      |> update_in(~w(payload inputs mission assets), &[owner | &1])
      |> put_in(~w(payload inputs hardware authored_payloads demo-2), [])
      |> put_in(~w(payload report remaining_resource_budgets demo-2), owner["resource_budgets"])
      |> F.bind()

    assert Checker.snapshot(mixed)["status"] == "passed"
    Reference.source!(mixed)

    bad =
      put_in(mixed, ~w(payload report activities) ++ [Access.at(0), "asset_id"], "demo-2")
      |> F.rehash()

    assert_raise ArgumentError, ~r/demo-2 does not own.*illumination/, fn ->
      Reference.source!(bad)
    end

    assert Enum.any?(Checker.snapshot(bad)["issues"], &(&1["code"] == "payload_ownership"))
  end

  test "revision, scoped skip and subsequent advances retain compiled hardware", ctx do
    result = Operations.validate(ctx.operations, F.load(ctx.snapshots))
    assert result["issues"] == []
    assert result["status"] == "passed"
    base = ctx.baseline["payload"]
    assert get_in(base, ["inputs", "study", "spacecraft_designs"]) == nil
    checked = Checker.snapshot(ctx.baseline)
    battery = checked["expected_battery"]["demo-3"]["battery"]
    assert battery["generation_basis"] == "saved_evidence"
    assert battery["charge_limited_wh"] > 0
    assert checked["expected_storage"] != nil

    for {_, s} <- ctx.snapshots do
      assert s["payload"]["inputs"]["hardware"] === base["inputs"]["hardware"]

      if s["snapshot_id"] do
        assert s["payload"]["report"]["design_provenance"] === base["report"]["design_provenance"]
        Reference.source!(s)
      end
    end
  end

  test "two design selections and an authored owner keep their payloads, mode loads and wheel order" do
    alias Orbital.MissionReference.Design.Replay
    alias Orbital.MissionVerification.PlanValidation.Hardware

    load = fn app, path ->
      app |> Application.app_dir(path) |> File.read!() |> Orbital.Components.Catalog.decode!()
    end

    mission =
      load.(:orbital_mission_reference, "priv/studies/reflect_like_assessment_reference.json")

    study =
      load.(:orbital_mission_reference, "priv/studies/reflect_like_assessment_planning.json")

    {mission, study} =
      Enum.reduce([{"demo-1", "rated_"}, {"demo-2", "conditioned_"}], {mission, study}, fn {id,
                                                                                            prefix},
                                                                                           {m, s} ->
        m =
          update_in(m, ["assets"], fn assets ->
            Enum.map(assets, fn a ->
              if a["id"] == id, do: Map.drop(a, ~w(payloads dry_mass_kg)), else: a
            end)
          end)

        d = load.(:orbital_components, "priv/examples/#{prefix}spacecraft_design.json")
        c = load.(:orbital_components, "priv/examples/#{prefix}spacecraft_conditions.json")

        s =
          s
          |> update_in(["resources", "assets"], &Map.delete(&1, id))
          |> Map.update("spacecraft_designs", %{id => d}, &Map.put(&1, id, d))
          |> Map.update("operating_conditions", %{id => c}, &Map.put(&1, id, c))

        s =
          if prefix == "rated_",
            do:
              update_in(s, ["path_constraints", "assets", id, "modes"], fn modes ->
                Map.new(modes, fn {k, v} -> {k, Map.delete(v, "power_load_w")} end)
              end),
            else: s

        {m, s}
      end)

    {inputs, refs} =
      Replay.baseline(mission, study, catalog_snapshot: Orbital.Components.Catalog.snapshot!())

    report =
      Orbital.MissionReference.Attitude.Reference.run!(inputs["mission"], inputs["study"])
      |> Replay.attach(refs)

    Replay.verify!(inputs, report)
    Hardware.verify!(inputs, report)

    for bad <- [
          update_in(inputs, ~w(hardware spacecraft_designs), fn d ->
            %{"demo-1" => d["demo-2"], "demo-2" => d["demo-1"]}
          end),
          update_in(
            inputs,
            ~w(study resources assets demo-1) ++
              [Access.at(1), "configuration", "wheel_axes_body"],
            &Enum.reverse/1
          ),
          put_in(
            inputs,
            ~w(study path_constraints assets demo-1 modes maneuver power_load_w),
            100
          ),
          update_in(
            inputs,
            ["mission", "assets", Access.at(2), "payloads"],
            &Map.delete(&1, "illumination")
          )
        ] do
      assert_raise ArgumentError, fn -> Replay.verify!(bad, report) end
      assert_raise ArgumentError, fn -> Hardware.verify!(bad, report) end
    end
  end

  defp reject(s) do
    rebound = F.bind(s)
    assert_raise ArgumentError, fn -> Reference.source!(rebound) end
    assert Checker.snapshot(rebound)["status"] == "failed"
  end

  test "rehashed inputs cannot change catalog selections, design, conditions or effective hardware",
       %{baseline: s} do
    h = ~w(payload inputs hardware)
    fact = h ++ ~w(catalog records) ++ [Access.at(0)] ++ ~w(value facts nominal_energy value)
    bad = put_in(s, fact, 99)
    reject(bad)

    assert [%{"code" => "hardware_binding", "message" => reason}] =
             Checker.snapshot(F.bind(bad))["issues"]

    assert reason =~ "catalog pin"
    assert_raise ArgumentError, ~r/pin|digest/, fn -> Reference.source!(F.bind(bad)) end
    new_record = get_in(bad, h ++ ~w(catalog records) ++ [Access.at(0), "value"])

    reject(
      put_in(
        bad,
        h ++ ~w(catalog bindings) ++ [Access.at(0)] ++ ~w(value component sha256),
        Checker.digest(new_record)
      )
    )

    reject(
      put_in(
        s,
        h ++ ~w(catalog bindings) ++ [Access.at(0)] ++ ~w(value parameters capacity_wh unit),
        "J"
      )
    )

    reject(
      put_in(s, h ++ ~w(spacecraft_designs demo-3 instances) ++ [Access.at(0), "quantity"], 3)
    )

    reject(put_in(s, h ++ ~w(operating_conditions demo-3 initial_state initial_wh value), 60))

    reject(
      put_in(
        s,
        ~w(payload inputs study resources assets demo-3) ++
          [Access.at(0), "configuration", "max_discharge_bus_w"],
        99
      )
    )

    reject(put_in(s, ~w(payload inputs study spacecraft_designs), %{}))
    reject(update_in(s, ~w(payload inputs), &Map.delete(&1, "hardware")))
    reject(update_in(s, ~w(payload report), &Map.delete(&1, "design_provenance")))
    reject(put_in(s, ~w(payload inputs mission assets) ++ [Access.at(0), "payloads"], %{}))

    reject(
      put_in(s, ~w(payload inputs mission assets) ++ [Access.at(0), "payloads", "imaging"], %{})
    )

    reject(put_in(s, ~w(payload report activities) ++ [Access.at(0), "asset_id"], "other"))
  end

  test "only ledger-backed state is substituted", ctx do
    child = ctx.snapshots["step-02-revised_snapshot.json"]

    reject(
      put_in(
        child,
        ~w(payload inputs study resources assets demo-3) ++
          [Access.at(0), "configuration", "initial_wh"],
        80
      )
    )

    reject(
      put_in(child, ~w(payload inputs hardware provenance_sha256), String.duplicate("0", 64))
    )
  end

  test "each cadence checks the independent interval evidence", %{baseline: s} do
    models = ~w(payload report attitude_planning resource_feasibility assets demo-3 models)
    level = models ++ [Access.at(0), "levels", Access.at(0)]
    sample = level ++ ["samples", Access.at(1)]

    for path <- [
          sample ++ ~w(state energy_wh),
          sample ++ ~w(state curtailed_wh),
          sample ++ ~w(state unserved_wh),
          sample ++ ["checks", Access.at(2), "margin"],
          sample ++ ~w(metrics generation_w),
          sample ++
            ~w(metrics generation_evidence panels) ++ [Access.at(0), "unshadowed_incident_w"],
          level ++ ~w(final_state energy_wh),
          level ++ ~w(minimum_margins battery_discharge_power margin),
          models ++ [Access.at(1), "levels", Access.at(0), "final_state", "stored_bit"]
        ] do
      bad = put_in(s, path, 999) |> F.rehash()
      assert Checker.snapshot(bad)["status"] == "failed", inspect(path)
    end
  end

  test "bus clipping, saturation, depletion and seeded producer parity" do
    {_, study, _} = F.inputs()

    c =
      hd(study["resources"]["assets"]["demo-3"])["configuration"]
      |> Map.merge(%{
        "initial_wh" => 5,
        "reserve_wh" => 0,
        "charge_efficiency" => 0.5,
        "discharge_efficiency" => 0.8
      })

    run = fn limits, generation, load ->
      config = Map.merge(c, limits) |> put_in(["generation", "power_w"], generation)
      result = Battery.integrate(config, [%{a: 0, b: 3600, load: load}])
      {:ok, session, _} = Producer.prepare(nil, nil, config)
      input = %{mode: %{"parameters" => %{"power_load_w" => load}}, phase: "hold", epoch_s: 1800}
      {:ok, state, _} = Producer.step(Producer.initial(session), input, 3600, session)
      for {key, value} <- state, do: assert_in_delta(result[key], value, 1.0e-10)
      result
    end

    assert run.(%{"max_charge_bus_w" => 4}, 20, 0)["energy_wh"] == 7
    assert run.(%{"max_charge_bus_w" => 12}, 20, 0)["curtailed_wh"] == 10
    assert run.(%{"max_discharge_bus_w" => 2}, 0, 10)["energy_wh"] == 2.5
    assert run.(%{"max_discharge_bus_w" => 6}, 0, 10)["unserved_wh"] == 6
    :rand.seed(:exsss, {82, 16, 77})

    for _ <- 1..100,
        do:
          run.(
            %{
              "max_charge_bus_w" => :rand.uniform(20),
              "max_discharge_bus_w" => :rand.uniform(20)
            },
            :rand.uniform(40),
            :rand.uniform(40)
          )
  end

  test "piecewise power splits at half-open boundaries and leaves gaps unknown" do
    interval = fn a, b, w -> %{"starts_at_s" => a, "ends_at_s" => b, "power_w" => w} end

    g = %{
      "kind" => "piecewise_constant",
      "intervals" => [interval.(0, 10, 2), interval.(10, 15, 0)]
    }

    assert {:ok, [%{a: 0, b: 10, generation: 2}, %{a: 10, b: 15, generation: 0}]} =
             Battery.split(g, [%{a: 0, b: 15}])

    assert {:unsupported, _} = Battery.split(g, [%{a: 0, b: 16}])
  end
end
