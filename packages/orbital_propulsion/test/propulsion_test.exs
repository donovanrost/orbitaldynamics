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

  defp modes(d, modes), do: put_in(d, ["parameters", "modes", "value"], modes)
  defp reserves(c, rows), do: put_in(c, ["policy", "reserves", "value"], rows)
  defp kg(v), do: %{"name" => "held", "source" => "test", "basis" => "kg", "value" => v}

  test "mode issues retain selection and numerical precedence", %{catalog: cat, design: d} do
    mode = d["parameters"]["modes"]["value"]["bol"]
    [m] = mode["members"]

    for {bad, message} <- [
          {%{}, "expected a nonempty member list"},
          {%{"members" => [%{}]}, "expected instance and binding"},
          {%{"members" => [%{m | "instance" => "absent"}]}, "unknown thruster selection"},
          {%{"members" => [Map.put(m, "indices", [])]}, "expected unit indices"},
          {%{"members" => [Map.put(m, "indices", [4])]}, "invalid unit index"},
          {%{"members" => [m, m]}, "duplicate physical unit"},
          {Map.put(mode, "efficiency", "bad"), "invalid thrust efficiency"}
        ] do
      assert {:error, [%{"path" => "$.parameters.modes.bol", "message" => ^message}]} =
               Propulsion.compile(modes(d, %{"bol" => bad}), cat)
    end

    pair = Map.put(m, "indices", [0, 1])

    for {delta, outcome} <- [{-1, :error}, {0, :error}, {1, :ok}] do
      <<bits::64>> = <<2.0e-12::float>>
      <<y::float>> = <<bits + delta::64>>
      axes = [[1, 0, 0], [-1, y, 0], [0, 1, 0], [0, 0, 1]]

      design =
        put_in(d, ["instances", Access.at(0), "mounting"], Enum.map(axes, &%{"axis_body" => &1}))

      a = %{"members" => [pair]}
      assert {^outcome, _} = Propulsion.compile(modes(design, %{"a" => a}), cat)

      message =
        if outcome == :ok, do: "invalid thrust efficiency", else: "cancelled thrust resultant"

      bad = modes(design, %{"a" => Map.put(a, "efficiency", "bad"), "z" => %{}})

      assert {:error, [%{"path" => "$.parameters.modes.a", "message" => ^message}]} =
               Propulsion.compile(bad, cat)
    end
  end

  test "unused mounts are checked before later mount counts", %{catalog: cat, design: d} do
    d = modes(d, Map.take(d["parameters"]["modes"]["value"], ["electric"]))
    <<bits::64>> = <<1.0000000001::float>>

    for delta <- [-1, 0, 1] do
      <<x::float>> = <<bits + delta::64>>

      design =
        put_in(d, ["instances", Access.at(0), "mounting", Access.at(0), "axis_body"], [x, 0, 0])

      if delta == -1 do
        assert {:ok, _} = Propulsion.compile(design, cat)
      else
        bad = update_in(design, ["instances", Access.at(1)], &Map.delete(&1, "mounting"))

        assert {:error,
                [
                  %{
                    "path" => "$.instances[0].bindings[0]",
                    "message" => "expected unit mounting direction"
                  }
                ]} = Propulsion.compile(bad, cat)
      end
    end
  end

  test "load, reserve and optional volume boundaries and precedence", %{
    catalog: cat,
    design: d,
    conditions: c
  } do
    {:ok, a} = Propulsion.compile(d, cat)

    for {load, rows, usable} <- [
          {0, [], 0},
          {5, [kg(5)], 0},
          {200, [kg(1), %{kg(0.01) | "basis" => "fraction_of_max_load"}], 197}
        ] do
      doc = put_in(c, ["initial_state", "loaded_kg", "value"], load) |> reserves(rows)
      assert {:ok, %{system: s}} = Propulsion.instantiate(a, doc)
      assert s.usable_kg == usable
      assert s.floor_kg == 45 + load - usable
    end

    small = put_in(a.hardware.tank["volume_m3"], 0.005)
    assert {:ok, %{system: %{ullage_m3: +0.0}}} = Propulsion.instantiate(small, c)
    absent = update_in(a.hardware.tank, &Map.delete(&1, "density_kg_m3"))
    assert {:ok, %{system: %{ullage_m3: nil}}} = Propulsion.instantiate(absent, c)
    tiny = put_in(a.hardware.tank["volume_m3"], 0.001)

    for {rows, msg} <- [
          {[kg(6)], "reserves exceed loaded mass"},
          {[kg(6), %{}], "invalid sourced reserve"},
          {"bad", "expected list"}
        ] do
      assert {:error, [%{"path" => "$.policy.reserves.value", "message" => ^msg}]} =
               Propulsion.instantiate(tiny, reserves(c, rows))
    end

    bad = put_in(c, ["initial_state", "loaded_kg", "value"], 201) |> reserves([%{}])

    assert {:error,
            [
              %{
                "path" => "$.initial_state.loaded_kg.value",
                "message" => "expected load within tank rating"
              }
            ]} = Propulsion.instantiate(a, bad)
  end

  test "compiled evidence and binary64 fields match the original ground implementation", %{
    catalog: cat,
    design: d,
    conditions: c
  } do
    {:ok, a} = Propulsion.compile(d, cat)
    {:ok, %{system: s}} = Propulsion.instantiate(a, c)

    assert a.evidence["hardware_sha256"] ==
             "bf9a94d09397340687def185e85fa5b689ad47dd607648e8041711119187efe4"

    assert a.digest == "fb439727ffa05b6cb891b1743c0d516ad6045f638c4ba8ffe6a5927aa852c681"
    assert s.digest == "8010bb5ecf661c69d0f9760a7bcc3d99188acc537cfdf85df5bd4632f6c46218"
    assert {s.floor_kg, s.usable_kg, s.ullage_m3} === {45.2, 4.8, 0.245}
    [member] = d["parameters"]["modes"]["value"]["bol"]["members"]

    partial =
      put_in(d, ["parameters", "modes", "value", "bol", "members"], [
        Map.put(member, "indices", [0, 2])
      ])

    {:ok, b} = Propulsion.compile(partial, cat)
    points = Map.put(a.hardware.modes, "subset", b.hardware.modes["bol"])

    words =
      Map.new(points, fn {name, p} ->
        fields = [p.thrust_n, p.isp_s, p.mass_flow_kg_s | p.axis_body]
        {name, Base.encode16(for x <- fields, into: <<>>, do: <<x::float>>)}
      end)

    assert words == %{
             "bol" =>
               "400F838B8C811C17406B150BECBEF4233F5E605CFE5D33493FF000000000000000000000000000000000000000000000",
             "electric" =>
               "3F947AE147AE147B4092C000000000003EBC8369B8D5183E3FF000000000000000000000000000000000000000000000",
             "eol" =>
               "3FF936093D34167940689EC505C4DDF23F4ABB331D47C6BB3FF000000000000000000000000000000000000000000000",
             "op" =>
               "40060F48158D93A94069D9E87941E90B3F5646AA98667AF03FF000000000000000000000000000000000000000000000",
             "subset" =>
               "3FFFC202BD998102406B4ABA5AEFEADD3F4E605CFE5D33493FEFC10EE11FC8A53FB6657D35989CD13FB6657D35989CD1"
           }
  end
end
