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
end
