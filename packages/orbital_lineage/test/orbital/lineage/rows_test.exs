defmodule Orbital.Lineage.RowsTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Rows

  test "builds computed and passthrough fields and drops nils" do
    spec = %{
      computed: [
        {"id", {:text, ["row:", {:first, ["id", {:env, :rank}]}]}},
        {"rank", {:env, :rank}},
        {"status", {:call, :status, [{:default, "state", "new"}]}},
        {"row", :row},
        {"nested", {:path, ["a", "b"]}},
        {"auth", {:first, [{:from, :req, "auth"}, {:from, :rule, "auth"}]}},
        {"bound_map", {:non_empty, {:bound, :empty}}},
        {"first_pos", {:first_where, &(is_number(&1) and &1 > 0), ["zero", "pos"]}},
        {"mapped", {:map, &to_string/1, "pos"}},
        {"fun", {:fun, &Map.keys/1}},
        {"env_fun", {:env_fun, fn row, env -> {row["pos"], env.rank} end}},
        {"const", {:const, false}},
        {"from_path", {:from_path, :req, ["x", "y"]}}
      ],
      passthrough: ["pos", "absent"]
    }

    row = %{"zero" => 0, "pos" => 2, "a" => %{"b" => 1}}

    env = %{
      rank: 4,
      functions: %{status: &String.upcase/1},
      bound: %{req: %{"auth" => nil, "x" => %{"y" => 9}}, rule: %{"auth" => "r"}, empty: %{}}
    }

    built = Rows.build(spec, row, env)

    assert built["id"] == "row:4"
    assert built["status"] == "NEW"
    assert built["row"] == row
    assert built["nested"] == 1
    assert built["auth"] == "r"
    refute Map.has_key?(built, "bound_map")
    assert built["first_pos"] == 2
    assert built["mapped"] == "2"
    assert built["env_fun"] == {2, 4}
    assert built["const"] == false
    assert built["from_path"] == 9
    assert built["pos"] == 2
    refute Map.has_key?(built, "absent")
  end

  test "fill_absent puts only values the target lacks" do
    row = %{"a" => 1, "b" => "", "c" => nil, "d" => 4}
    target = %{"a" => 9, "b" => "kept", "c" => [], "e" => %{}}

    filled =
      Rows.fill_absent(target, row, [
        {"a", "a"},
        {"b", "b"},
        {"c", "d"},
        {"e", "d"},
        {"f", {:first, ["c", "d"]}},
        {"g", "c"}
      ])

    assert filled == %{"a" => 9, "b" => "kept", "c" => 4, "e" => 4, "f" => 4}
  end
end
