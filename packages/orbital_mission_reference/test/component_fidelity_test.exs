defmodule Orbital.MissionReference.ComponentFidelityTest do
  use ExUnit.Case, async: true
  alias Orbital.Components.{Catalog, Fidelity, FidelityDeclaration, FidelityReport, Record}
  alias Orbital.MissionReference.Design

  setup_all do
    %{
      snapshot: Catalog.snapshot!(),
      declarations: Design.declared_variants()
    }
  end

  @tag :tmp_dir
  test "bundled report reproduces the published files and classifies every pinned fact", ctx do
    {:ok, r} = Fidelity.catalog(ctx.snapshot, ctx.declarations)
    assert FidelityReport.issues(r) == []
    assert Enum.all?(r["entries"], &(&1["origin"]["id"] == "builtin"))

    entries =
      Map.new(
        Enum.reject(r["entries"], fn e ->
          Enum.any?(e["bindings"], &(&1["model"]["variant"] in ~w(state_power_v1 rated_cell_v2)))
        end),
        &{&1["component"]["id"], &1}
      )

    pair = fn name ->
      Enum.find(
        entries["example." <> name]["bindings"],
        &(&1["model"]["id"] != "components.mass_properties")
      )
    end

    battery = pair.("battery")
    assert battery["parameters"]["capacity_wh"]["ancestors"] == ~w(nominal_voltage rated_charge)
    assert battery["facts"]["mass"]["effects"] == ["mass"]

    assert battery["out_of_scope"] == [
             %{
               "id" => "mass",
               "description" => "Part mass does not enter this model.",
               "facts" => ["mass"]
             }
           ]

    wheel = pair.("reaction_wheel")
    assert wheel["facts"]["torque_speed"]["type"] == "curve"

    assert wheel["parameters"]["max_motor_torque_nm"]["ancestors"] ==
             ~w(bidirectional torque_speed)

    assert wheel["facts"]["max_speed"]["effects"] == ["speed"]

    for id <- ~w(bidirectional motor_torque) do
      assert wheel["facts"][id]["source"] ==
               ctx.snapshot.records[{"example.reaction_wheel", "2"}]["facts"][id]["source"]
    end

    for name <- ~w(panel mirror),
        do: assert(Enum.any?(pair.(name)["not_represented"], &(&1["facts"] == [])))

    [radio_mass] = entries["example.transceiver"]["bindings"]
    assert radio_mass["facts"]["mass"]["usage"] == "selected"
    assert radio_mass["facts"]["frequency"]["effects"] == ["non_mass_properties"]

    targets = Map.new(ctx.declarations, &{&1["model"], &1})

    for entry <- r["entries"], b <- entry["bindings"] do
      assert Map.fetch(b, "validation_record") ==
               Map.fetch(targets[b["model"]], "validation_record")

      refute Enum.any?(b["facts"], fn {_, f} -> f["usage"] == "unclassified" end)
    end

    Mix.Tasks.Orbital.Mission.ComponentFidelity.run([ctx.tmp_dir])

    for ext <- ~w(md json) do
      file = "component_fidelity_report." <> ext
      assert File.read!(Path.join(ctx.tmp_dir, file)) == File.read!(Path.join("../../docs", file))
    end
  end

  test "independent selection and ancestry edges, spread and conditional alternatives", ctx do
    r = ctx.snapshot.records[{"example.battery", "1"}]
    b = ctx.snapshot.bindings[{"example.battery_binding", "1"}]
    [d | _] = ctx.declarations
    hot = %{"temperature" => %{"value" => 60, "unit" => "Cel"}}
    cold = put_in(hot, ["temperature", "value"], 25)

    sample =
      r["facts"]["nominal_voltage"]
      |> Map.merge(%{"property" => "energy", "unit" => "Wh", "conditions" => hot})

    range = sample |> Map.delete("value") |> Map.merge(%{"min" => 11, "typ" => 12})
    single = Map.delete(range, "min")
    tolerant = Map.put(sample, "tolerance", %{"kind" => "absolute", "plus" => 1, "minus" => 1})

    extras = %{
      "shared" => range,
      "single" => single,
      "tolerant" => tolerant,
      "same" => sample,
      "different" => Map.put(sample, "conditions", cold),
      "missing" => Map.delete(sample, "conditions"),
      "unknown" => sample |> Map.put("property", "other") |> Map.delete("conditions"),
      "condition_only" => Map.put(sample, "property", "other"),
      "other_charge" => Map.put(r["facts"]["rated_charge"], "conditions", cold)
    }

    r = update_in(r, ["facts"], &Map.merge(&1, extras))

    r =
      put_in(r, ["facts", "nominal_energy", "source", "inputs"], [
        "shared",
        "single",
        "rated_charge"
      ])

    names = ~w(first second third fourth)

    selections =
      Enum.zip(names, [
        {"shared", "typ"},
        {"shared", "typ"},
        {"single", "typ"},
        {"tolerant", "value"}
      ])

    b =
      Enum.reduce(selections, b, fn {name, {id, stat}}, b ->
        put_in(b, ["parameters", name], %{"fact" => id, "statistic" => stat, "unit" => "Wh"})
      end)

    d =
      Enum.reduce(names, d, fn name, d ->
        put_in(d, ["binding_parameters", name], d["binding_parameters"]["capacity_wh"])
      end)

    b = put_in(b, ["component", "sha256"], Record.digest(r))

    snapshot = %{
      ctx.snapshot
      | records: %{{r["id"], r["record_revision"]} => r},
        bindings: %{{b["id"], b["binding_revision"]} => b}
    }

    assert {:ok, %{"entries" => [%{"bindings" => [pair]}]}} = Fidelity.catalog(snapshot, [d])
    assert pair["facts"]["shared"]["selected_by"] == ~w(first second)
    assert pair["facts"]["shared"]["ancestor_of"] == ["capacity_wh"]
    assert pair["facts"]["other_charge"]["alternatives"] == %{"rated_charge" => "unrecorded"}
    assert pair["facts"]["condition_only"]["effects"] == ["temperature"]
    assert pair["facts"]["condition_only"]["usage"] == "unused"

    assert "condition_only" in Enum.find(pair["not_represented"], &(&1["id"] == "temperature"))[
             "facts"
           ]

    assert pair["facts"]["unknown"]["usage"] == "unclassified"

    for {id, rel} <- [{"same", "equal"}, {"different", "different"}, {"missing", "unrecorded"}],
        do: assert(pair["facts"][id]["alternatives"]["shared"] == rel)

    for name <- ~w(first second fourth), do: assert(pair["parameters"][name]["spread_unused"])
    refute pair["parameters"]["third"]["spread_unused"]
  end

  test "external snapshots, model compatibility and declaration errors fail closed", ctx do
    s = ctx.snapshot
    [d | rest] = ctx.declarations

    assert {:error, [_ | _]} =
             Fidelity.catalog(
               %{s | records: Map.delete(s.records, {"example.battery", "1"})},
               ctx.declarations
             )

    assert {:error, [_ | _]} =
             Fidelity.catalog(
               put_in(
                 s,
                 [:bindings, {"example.battery_binding", "1"}, "component", "record_revision"],
                 "bad"
               ),
               ctx.declarations
             )

    assert {:error, [_ | _]} = Fidelity.catalog(s, rest)

    assert {:error, [_ | _]} =
             Fidelity.catalog(s, [Map.put(d, "component_kinds", ["wrong"]) | rest])

    assert {:error, [_ | _]} =
             Fidelity.catalog(s, [put_in(d, ["binding_parameters"], %{}) | rest])

    for invalid <- [
          Map.put(d, "unknown", true),
          put_in(d, ["binding_parameters", "capacity_wh", "unit"], "bananas"),
          Map.update!(d, "not_represented", &(&1 ++ &1))
        ] do
      refute FidelityDeclaration.issues(invalid) == []
    end
  end
end
