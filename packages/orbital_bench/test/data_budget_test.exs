defmodule Orbital.Bench.DataBudgetTest do
  use ExUnit.Case, async: true
  alias Orbital.DataStorage
  alias Orbital.MissionReference.{Attitude.Reference, ReferenceMission, Resource.DataBudget}
  alias Orbital.MissionVerification.PlanValidation.Budget
  alias Orbital.Link.{PassCapacity, PassExample}
  alias Orbital.Resources.{ResourceProjection, ResourceStateTrace}

  defp inputs do
    dir = Application.app_dir(:orbital_mission_reference, "priv/studies")
    study = ReferenceMission.load!(Path.join(dir, "illumination_recorder.json"))
    mission = ReferenceMission.load!(Path.join(dir, study["mission_manifest"]))
    {study, mission}
  end

  test "saved full recorder history reproduces fixture; substitution requires source verification" do
    {study, mission} = inputs()
    report = Reference.run!(mission, study)
    b = DataBudget.build(study, report)
    assert b == :json.decode(File.read!("study_results/illumination_data_budget_v1.json"))
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(b)
    assert DataStorage.markdown(b) == File.read!("test/fixtures/illumination_data_budget.md")
    src = %{"study" => study, "mission" => mission}
    assert :ok = Budget.verify(src, report, b)

    replaced =
      update_in(b["assets"], ["demo-1", "ledger"], fn rows ->
        Enum.map(rows, fn
          %{"kind" => "generation"} = r -> Map.put(r, "source_id", "substituted")
          r -> r
        end)
      end)
      |> DataStorage.budget()

    assert :ok = DataStorage.replay(replaced)
    assert {:error, _} = Budget.verify(src, report, replaced)

    path = [
      "attitude_planning",
      "resource_feasibility",
      "assets",
      "demo-1",
      "models",
      Access.at(1),
      "levels",
      Access.at(0),
      "samples"
    ]

    for change <- [fn _ -> [] end, &Enum.drop(&1, 2)] do
      compact = update_in(report, path, change)
      assert DataBudget.build(study, compact)["fleet"]["coverage"] == "indeterminate"
    end
  end

  test "required playback pre-empts allocation and only draws data available by its interval" do
    {study, mission} = inputs()

    study =
      study
      |> put_in(
        ["path_constraints", "assets", "demo-1", "modes", "reflecting", "delivery_rate_bit_s"],
        500_000
      )
      |> put_in(
        ["path_constraints", "assets", "demo-1", "modes", "standby", "data_rate_bit_s"],
        100
      )
      |> put_in(
        ["data_storage_operations", "demo-1", "downlink_contacts", Access.at(0), "starts_at_s"],
        study["horizon"]["starts_at_s"]
      )

    report = Reference.run!(mission, study)
    budget = DataBudget.build(study, report)
    assert :ok = Budget.verify(%{"study" => study, "mission" => mission}, report, budget)
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(budget)

    model =
      Enum.find(
        report["attitude_planning"]["resource_feasibility"]["assets"]["demo-1"]["models"],
        &(&1["id"] == "recorder")
      )

    final = List.last(model["levels"])["final_state"]
    assert final["preempted_downlink_bit"] > 0
    contacts = budget["spacecraft"]["demo-1"]["contacts"]
    assert_in_delta contacts["allocated-pass"]["delivered_bit"], final["downlinked_bit"], 0.001
    deliveries = Map.delete(contacts, "allocated-pass")

    assert_in_delta Enum.sum_by(deliveries, fn {_, c} -> c["delivered_bit"] end),
                    final["delivered_bit"],
                    0.001

    [activity] = report["activities"]
    contact = Map.fetch!(deliveries, "delivery:" <> activity["id"])
    assert contact["delivered_bit"] > 0
    assert %{"generated_bit" => later} = budget["spacecraft"]["demo-1"]["sources"]["terminal"]
    assert later > 0
    refute Map.has_key?(contact["by_source_bit"], "terminal")
  end

  test "transition housekeeping is continuous and a draining recorder retains its initial peak" do
    {study, mission} = inputs()
    modes = ["path_constraints", "assets", "demo-1", "modes"]
    study = put_in(study, modes ++ ["maneuver", "data_rate_bit_s"], 100)
    r = Reference.run!(mission, study)
    b = DataBudget.build(study, r)
    housekeeping = b["spacecraft"]["demo-1"]["sources"]["transition"]
    assert housekeeping["source_kind"] == "continuous" and housekeeping["generated_bit"] > 0
    assert housekeeping["completion_s"] == :null and housekeeping["product_latency_s"] == :null
    assert :ok = Budget.verify(%{"mission" => mission, "study" => study}, r, b)

    study =
      update_in(
        study,
        modes,
        &Map.new(&1, fn {k, m} -> {k, Map.put(m, "data_rate_bit_s", 0)} end)
      )

    r = Reference.run!(mission, study)
    b = DataBudget.build(study, r)
    assert b["spacecraft"]["demo-1"]["peak_bit"] == 1_000_000
    assert b["spacecraft"]["demo-1"]["peak_at_s"] == study["horizon"]["starts_at_s"]
    assert :ok = Budget.verify(%{"study" => study, "mission" => mission}, r, b)
  end

  test "zero-yield pass remains identifiable and incompatible time declarations fail" do
    {study, mission} = inputs()

    contact =
      PassExample.contact()
      |> Map.merge(%{
        "spacecraft_id" => "demo-1",
        "starts_at_s" => 820_497_810,
        "ends_at_s" => 820_497_848
      })

    radio = put_in(PassExample.declaration(), [:spacecraft, :spacecraft_id], "demo-1")

    pass =
      PassCapacity.build(
        contact,
        PassCapacity.prepare(radio, PassExample.policy()),
        fn _ -> PassExample.geometry(100, 0) end,
        PassExample.source(),
        PassExample.controls()
      )

    assert pass["supported_bits"] == 0

    c =
      Map.merge(contact, %{
        "effective_allocation_status" => "allocated",
        "downlink_pass_capacity" => pass
      })

    wrapper = %{
      "epoch_origin" => "J2000",
      "time_scale" => "utc",
      "source" => "study declaration",
      "contacts" => [c]
    }

    study =
      put_in(study, ["data_storage_operations", "demo-1"], %{
        "initial_bit" => 1.0e6,
        "allocated_passes" => wrapper
      })

    report = Reference.run!(mission, study)
    b = DataBudget.build(study, report)

    assert %{"capacity_id" => id, "offered_bit" => offered} =
             b["spacecraft"]["demo-1"]["contacts"]["dl_1"]

    assert id == pass["id"] and offered == 0
    assert :ok = Budget.verify(%{"study" => study, "mission" => mission}, report, b)

    load = fn name ->
      Application.app_dir(:orbital_components, "priv/examples/recorder_spacecraft_#{name}.json")
      |> File.read!()
      |> JSON.decode!()
    end

    src = %{"transcription" => "assumed", "basis" => "Study recorder allocation"}

    conditions =
      load.("conditions")
      |> put_in(["initial_state", "initial_bit"], %{
        "value" => 1.0e6,
        "unit" => "bit",
        "source" => src
      })
      |> put_in(["loads", "allocated_passes"], %{"value" => wrapper, "source" => src})

    designed =
      study
      |> Map.delete("data_storage_operations")
      |> update_in(["resources", "assets"], &Map.delete(&1, "demo-1"))
      |> Map.put("spacecraft_designs", %{"demo-1" => load.("design")})
      |> Map.put("operating_conditions", %{"demo-1" => conditions})

    mission = update_in(mission, ["assets", Access.at(0)], &Map.delete(&1, "dry_mass_kg"))

    planned =
      Reference.run!(mission, designed, catalog_snapshot: Orbital.Components.Catalog.load!())

    ledger = DataBudget.build(designed, planned)
    assert ledger["spacecraft"]["demo-1"]["contacts"]["dl_1"]["capacity_id"] == pass["id"]
    assert :ok = DataStorage.replay(ledger)

    invalid =
      put_in(
        study,
        ["data_storage_operations", "demo-1", "allocated_passes", "time_scale"],
        "tai"
      )

    assert_raise ArgumentError, fn ->
      Orbital.MissionReference.Design.Study.storage_operations!(invalid)
    end

    assert_raise ArgumentError, fn ->
      study
      |> put_in(["data_storage_operations", "demo-1", "downlink_contacts"], [])
      |> Orbital.MissionReference.Design.Study.storage_operations!()
    end
  end

  test "campaign budgets preserve lost data across a later downlink, and use bound pass segments" do
    c = PassExample.contact()

    pass =
      PassCapacity.build(
        c,
        PassCapacity.prepare(PassExample.declaration(), PassExample.policy()),
        fn _ -> PassExample.geometry(100, 20) end,
        PassExample.source(),
        PassExample.controls()
      )

    c =
      Map.merge(c, %{
        "effective_allocation_status" => "allocated",
        "downlink_pass_capacity" => pass,
        "planned_data_volume_mb" => 6,
        "resource_effects" => %{"data_removed_mb" => 6}
      })

    obs = %{
      "spacecraft_id" => "sc_1",
      "id" => "collect",
      "type" => "observe",
      "starts_at_s" => 0,
      "ends_at_s" => 0,
      "estimated_storage_mb" => 10,
      "resource_effects" => %{"data_stored_mb" => 10}
    }

    summary = %{
      "spacecraft_id" => "sc_1",
      "storage_capacity_mb" => 5,
      "storage_used_mb" => 0,
      "battery_capacity_wh" => 100,
      "battery_energy_used_wh" => 0
    }

    projection = ResourceProjection.report([obs, c], [summary])
    [r] = projection["projected_resources"]
    assert r["projected_storage_overflow_mb"] == 5
    assert r["storage_limited_downlinked_mb"] == 5
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(projection)
    trace = ResourceStateTrace.trace([obs, c], summary)
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(trace)

    plan = %{
      "plan_id" => "example",
      "activities" => [obs, c],
      "resource_projection_report" => projection,
      "planning_horizon" => %{"duration_s" => 600}
    }

    shifted =
      update_in(
        plan,
        [
          "resource_projection_report",
          "projected_resources",
          Access.at(0),
          "activity_resource_flow"
        ],
        fn rows ->
          Enum.map(rows, fn r ->
            if r["activity_id"] == c["id"], do: Map.put(r, "starts_at_s", 100), else: r
          end)
        end
      )

    assert_raise ArgumentError, ~r/outside projected activity/, fn ->
      Orbital.Campaign.Planner.data_budget(shifted)
    end

    unbounded = ResourceProjection.report([obs, c], [Map.delete(summary, "storage_capacity_mb")])
    assert hd(unbounded["projected_resources"])["storage_limited_downlinked_mb"] == 10

    assert unbounded["assumptions"]["storage_model"] ==
             "starting_storage_used_mb + estimated_storage_produced_mb - storage_limited_downlinked_mb"

    b = Orbital.Campaign.Planner.data_budget(plan)
    contact = b["spacecraft"]["sc_1"]["contacts"]["dl_1"]
    assert contact["capacity_kind"] == "pass_capacity"
    assert_in_delta contact["offered_bit"], pass["supported_bits"], 1.0e-6
    assert contact["delivered_bit"] == 40_000_000
    assert b["fleet"]["covered_totals"]["overflow_bit"] == 40_000_000
  end
end
