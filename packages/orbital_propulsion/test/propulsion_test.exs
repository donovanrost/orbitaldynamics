defmodule Orbital.PropulsionTest do
  use ExUnit.Case, async: true
  alias Orbital.Components.{Binding, Catalog}
  alias Orbital.Propulsion

  setup_all do
    design =
      Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")
      |> File.read!()
      |> JSON.decode!()

    %{catalog: Catalog.load!(), design: design}
  end

  test "pinned statistics produce a common flow and the vector resultant", %{
    catalog: c,
    design: d
  } do
    {:ok, %{system: s, evidence: evidence}} = Propulsion.compile(d, c)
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

    {:ok, %{system: partial}} = Propulsion.compile(d, c)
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

  test "volume constrains loading independently of the mass rating", %{catalog: c, design: d} do
    tank_key = {"example.tank", "1"}
    binding_key = {"example.tank_value", "1"}
    record = put_in(c.records[tank_key], ["facts", "volume_m3", "value"], 0.001)

    binding =
      put_in(
        c.bindings[binding_key],
        ["component", "sha256"],
        Orbital.Components.Record.digest(record)
      )

    snapshot = %{
      c
      | records: Map.put(c.records, tank_key, record),
        bindings: Map.put(c.bindings, binding_key, binding)
    }

    d =
      update_in(d, ["instances"], fn instances ->
        Enum.map(instances, fn
          %{"id" => "tank", "bindings" => [pin]} = i ->
            %{i | "bindings" => [%{pin | "sha256" => Binding.digest(binding)}]}

          i ->
            i
        end)
      end)

    assert {:error, [%{"message" => "load exceeds tank volume"}]} =
             Propulsion.compile(d, snapshot)
  end

  test "rejects invalid masses, mounts, cancellation and unsupported ratings", %{
    catalog: c,
    design: d
  } do
    [cluster | rest] = d["instances"]

    for bad <- [
          put_in(d, ["parameters", "loaded_kg", "value"], 201),
          put_in(d, ["parameters", "dry_mass_kg", "unit"], "s"),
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
