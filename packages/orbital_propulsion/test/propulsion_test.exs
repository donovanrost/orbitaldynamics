defmodule Orbital.PropulsionTest do
  use ExUnit.Case, async: true
  alias Orbital.Components.{Binding, Catalog}
  alias Orbital.Propulsion

  setup_all do
    design =
      Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")
      |> File.read!()
      |> JSON.decode!()

    %{
      catalog: Catalog.load!(),
      design: design,
      conditions:
        Application.app_dir(
          :orbital_components,
          "priv/examples/propulsion_spacecraft_conditions.json"
        )
        |> File.read!()
        |> JSON.decode!()
    }
  end

  test "pinned statistics produce a common flow and the vector resultant", %{
    catalog: c,
    design: d,
    conditions: conditions
  } do
    {:ok, %{evidence: evidence} = compiled} = Propulsion.compile(d, c)
    {:ok, %{system: s}} = Propulsion.instantiate(compiled, conditions)
    {:ok, p} = Propulsion.operating_point(s, "bol")
    assert_in_delta p.thrust_n, 3.93923101205, 1.0e-10
    assert_in_delta p.isp_s, 220 * :math.cos(:math.pi() / 18), 1.0e-12
    assert_in_delta p.mass_flow_kg_s, 4 / (220 * 9.80665), 1.0e-15
    assert p.axis_body == [1.0, 0.0, 0.0]
    assert_in_delta s.modes["eol"].thrust_n, 0.4 * p.thrust_n, 1.0e-12
    assert_in_delta s.modes["op"].thrust_n, 0.7 * p.thrust_n, 1.0e-12
    assert s.modes["eol"].isp_s < s.modes["bol"].isp_s
    assert s.modes["electric"].isp_s == 1200
    assert s.ullage_m3 == 0.245
    assert Propulsion.spacecraft(s).dry_mass_kg == 45.2
    assert Enum.any?(evidence["origins"], &(&1["parameters"]["isp_s"]["statistic"] == "max"))
    [member] = get_in(d, ["parameters", "modes", "value", "bol", "members"])

    d =
      put_in(d, ["parameters", "modes", "value", "bol", "members"], [
        Map.put(member, "indices", [0, 2])
      ])

    {:ok, compiled} = Propulsion.compile(d, c)
    {:ok, %{system: partial}} = Propulsion.instantiate(compiled, conditions)
    axis = partial.modes["bol"].axis_body
    assert Enum.at(axis, 1) > 0
    assert Enum.at(axis, 1) == Enum.at(axis, 2)

    assert_in_delta partial.modes["bol"].thrust_n,
                    :math.sqrt(
                      4 * :math.pow(:math.cos(:math.pi() / 18), 2) +
                        2 * :math.pow(:math.sin(:math.pi() / 18), 2)
                    ),
                    1.0e-12
  end

  test "loading and sizing basis affect the pool while preserving compiled modes and dry mass evidence",
       ctx do
    design = put_in(ctx.design, ["mass", "system_margin", "fraction"], 0.2)
    {:ok, c} = Propulsion.compile(design, ctx.catalog)
    {:ok, first} = Propulsion.instantiate(c, ctx.conditions)

    basis = %{
      "value" => "basic",
      "source" => ctx.conditions["initial_state"]["loaded_kg"]["source"]
    }

    doc =
      ctx.conditions
      |> put_in(["policy", "dry_mass_basis"], basis)
      |> put_in(["initial_state", "loaded_kg", "value"], 4)

    {:ok, second} = Propulsion.instantiate(c, doc)
    assert first.system.dry_mass_kg == 54
    assert second.system.dry_mass_kg == 45
    assert first.system.mass_budget_sha256 == second.system.mass_budget_sha256
    assert first.evidence["compilation_sha256"] == second.evidence["compilation_sha256"]
    refute first.evidence["conditions"]["sha256"] == second.evidence["conditions"]["sha256"]

    assert second.evidence["provenance"]["$.loaded_kg"]["condition"]["subtree_path"] ==
             "$.initial_state.loaded_kg.value"

    for {value, path} <- [
          {201, "$.initial_state.loaded_kg.value"},
          {-1, "$.initial_state.loaded_kg.value"}
        ] do
      assert {:error, [%{"path" => ^path}]} =
               Propulsion.instantiate(
                 c,
                 put_in(doc, ["initial_state", "loaded_kg", "value"], value)
               )
    end
  end

  test "volume constrains loading independently of the mass rating", %{catalog: c, design: d} do
    tank_key = {"example.tank", "1"}
    record = put_in(c.records[tank_key], ["facts", "volume_m3", "value"], 0.001)

    {bindings, instances} =
      Enum.map_reduce(d["instances"], c.bindings, fn
        %{"id" => "tank"} = tank, index ->
          {pins, index} =
            Enum.map_reduce(tank["bindings"], index, fn pin, acc ->
              key = {pin["id"], pin["binding_revision"]}

              binding =
                put_in(acc[key]["component"]["sha256"], Orbital.Components.Record.digest(record))[
                  key
                ]

              {Map.put(pin, "sha256", Binding.digest(binding)), Map.put(acc, key, binding)}
            end)

          {Map.put(tank, "bindings", pins), index}

        other, index ->
          {other, index}
      end)

    snapshot = %{c | records: Map.put(c.records, tank_key, record), bindings: instances}
    {:ok, compiled} = Propulsion.compile(Map.put(d, "instances", bindings), snapshot)

    conditions =
      Application.app_dir(
        :orbital_components,
        "priv/examples/propulsion_spacecraft_conditions.json"
      )
      |> File.read!()
      |> JSON.decode!()

    assert {:error, [%{"message" => "load exceeds tank volume"}]} =
             Propulsion.instantiate(compiled, conditions)
  end

  test "rejects invalid masses, mounts, cancellation and unsupported ratings", %{
    catalog: c,
    design: d
  } do
    [cluster | rest] = d["instances"]

    for bad <- [
          put_in(d, ["parameters", "loaded_kg"], %{
            "value" => 201,
            "unit" => "kg",
            "source" => d["parameters"]["modes"]["source"]
          }),
          put_in(d, ["parameters", "dry_mass_kg"], %{
            "value" => 1,
            "unit" => "s",
            "source" => d["parameters"]["modes"]["source"]
          }),
          Map.put(d, "instances", [Map.delete(cluster, "mounting") | rest]),
          Map.put(d, "instances", [
            Map.put(cluster, "mounting", List.duplicate(%{"axis_body" => [2, 0, 0]}, 4)) | rest
          ]),
          Map.put(d, "instances", [
            Map.put(cluster, "mounting", Enum.map([1, -1, 1, -1], &%{"axis_body" => [&1, 0, 0]}))
            | rest
          ])
        ] do
      assert {:error, [%{"path" => _} | _]} = Propulsion.compile(bad, c)
    end

    [pin | others] = cluster["bindings"]
    key = {pin["id"], pin["binding_revision"]}
    binding = put_in(c.bindings[key], ["model", "variant"], "pressure_curve")

    d =
      Map.put(d, "instances", [
        Map.put(cluster, "bindings", [Map.put(pin, "sha256", Binding.digest(binding)) | others])
        | rest
      ])

    assert {:error, [%{"message" => "unsupported model or variant"}]} =
             Propulsion.compile(d, %{c | bindings: Map.put(c.bindings, key, binding)})
  end
end
