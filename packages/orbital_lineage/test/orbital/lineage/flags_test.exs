defmodule Orbital.Lineage.FlagsTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.{Flags, Project}

  test "flags are true when any condition holds and can refer to earlier flags" do
    fields = %{
      "n" => 2,
      "ids" => ["a"],
      "empty" => %{},
      "m" => %{"k" => 1},
      "x" => nil,
      "t" => true
    }

    flags =
      Flags.evaluate(fields, [
        {:helper, [{:positive, "n"}]},
        {"a", [{:nonempty_list, "empty_list"}, {:flag, :helper}]},
        {"b", [{:nonempty_map, "empty"}, {:present, "x"}]},
        {"c", [{:any_nonempty_map, ["empty", "m"]}, {true, "nope"}], :true_or_nil},
        {"d", [{:positive_sum, ["n", "x"]}, {:nonempty_list, "ids"}]},
        {"e", [{true, "t"}]},
        {"f", [{:nonempty_list, "nothing"}], :true_or_nil},
        {"g", [{:fun, &(&1["n"] == 2)}]}
      ])

    assert Map.take(flags, ["a", "b", "c", "d", "e", "f", "g"]) ==
             %{
               "a" => true,
               "b" => false,
               "c" => true,
               "d" => true,
               "e" => true,
               "f" => nil,
               "g" => true
             }
  end

  test "with_flags leaves helper flags out" do
    assert Project.with_flags(%{"n" => 1}, [{:h, [{:positive, "n"}]}, {"out", [{:flag, :h}]}]) ==
             %{"n" => 1, "out" => true}
  end

  test "any_present and any_nonempty_list look across fields" do
    fields = %{
      "m" => %{},
      "l" => [],
      "n" => nil,
      "v" => 0,
      "ids" => ["a"],
      "one" => "x",
      "counts" => %{"x" => "2"},
      "acts" => %{"none" => 1, "review_x" => 2},
      "only_none" => %{"none" => 1}
    }

    flags =
      Flags.evaluate(fields, [
        {"none", [{:any_present, ["m", "l", "n"]}]},
        {"some", [{:any_present, ["m", "v"]}]},
        {"lists", [{:any_nonempty_list, ["l", "n"]}]},
        {"lists_hit", [{:any_nonempty_list, ["l", "ids", "one"]}]},
        {"at", [{:positive_at, "counts", "x"}]},
        {"member", [{:member, "ids", "a"}]},
        {"except", [{:map_except, "acts", ["none"]}]},
        {"except_no", [{:map_except, "only_none", ["none"]}]},
        {"prefix", [{:map_key_prefix, "acts", "review"}]},
        {"prefix_no", [{:map_key_prefix, "only_none", "review"}]},
        {"not_member", [{:member, "ids", "b"}, {:member, "one", "y"}]},
        {"not_at", [{:positive_at, "counts", "y"}, {:positive_at, "v", "x"}]}
      ])

    assert flags ==
             %{
               "none" => false,
               "some" => true,
               "lists" => false,
               "lists_hit" => true,
               "at" => true,
               "member" => true,
               "except" => true,
               "except_no" => false,
               "prefix" => true,
               "prefix_no" => false,
               "not_member" => false,
               "not_at" => false
             }
  end
end
