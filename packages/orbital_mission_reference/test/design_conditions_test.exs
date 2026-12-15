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
