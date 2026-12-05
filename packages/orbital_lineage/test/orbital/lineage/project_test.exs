defmodule Orbital.Lineage.ProjectTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Project

  @summaries %{
    "fam" => %{
      "count" => 2,
      "row_count" => 5,
      "paths" => ["p"],
      "n" => "3.2",
      "total" => 1,
      "counts" => %{"a" => 1},
      "ids" => %{"k" => ["x"]},
      "list" => ["b", "a", "", nil, "b"],
      "nested" => %{"o" => %{"i" => 1}}
    }
  }

  test "operations over one family summary" do
    specs = [
      {"count", :identity_count},
      {"paths", :identity_field},
      {"n_count", :count, "n"},
      {"total", :numeric_sum},
      {"min", :numeric_min, "total"},
      {"counts", :merge_count_maps},
      {"ids", :merge_string_list_maps},
      {"list", :merge_string_lists},
      {"nested", :merge_nested_numeric_maps},
      {"nonblank", :merge_nonblank_string_lists, "list"}
    ]

    assert Project.project(@summaries, "fam", "p_", specs) == %{
             "p_count" => 2,
             "p_paths" => ["p"],
             "p_n_count" => 4,
             "p_total" => 1.0,
             "p_min" => 1.0,
             "p_counts" => %{"a" => 1},
             "p_ids" => %{"k" => ["x"]},
             "p_list" => ["a", "b"],
             "p_nested" => %{"o" => %{"i" => 1.0}},
             "p_nonblank" => ["a", "b"]
           }
  end

  test "an absent family projects to nil and identity operations need both counts" do
    assert Project.project(%{}, "fam", "", [{"c", :count}, {"i", :identity_count, "count"}]) ==
             %{"c" => nil, "i" => nil}

    assert Project.value(:identity_field, %{"fam" => %{"count" => 1}}, "fam", "count") == nil
  end

  test "copy declares defaults" do
    summary = %{"m" => %{"a" => 1}, "x" => "4", "c" => 0, "f" => nil}

    assert Project.copy(summary, [
             {"m", :map},
             {"missing_map", :map},
             {"missing_list", :list},
             {"x", :integer},
             {"c", :count},
             {"f", :fraction},
             {"x", :number},
             {"m", :value}
           ]) == %{
             "m" => %{"a" => 1},
             "missing_map" => %{},
             "missing_list" => [],
             "x" => 4.0,
             "c" => nil,
             "f" => 0.0
           }
  end

  test "copy can rename and keep only non-empty maps" do
    summary = %{"full" => %{"a" => 1}, "empty" => %{}, "n" => "3", "list" => []}

    assert Project.copy(summary, [
             {"full", :nonempty_map},
             {"empty", :nonempty_map},
             {"missing", :nonempty_map},
             {"list", :strict_map},
             {"renamed", :integer, "n"}
           ]) == %{
             "full" => %{"a" => 1},
             "empty" => nil,
             "missing" => nil,
             "list" => %{},
             "renamed" => 3
           }
  end

  test "family-wide counts" do
    summaries = %{"a" => %{"n" => 2}, "b" => %{"n" => "3"}, "c" => %{"n" => 0}}

    assert Project.value(:all_families_count, summaries, "a", "n") == 5

    assert Project.value(
             :merge_numeric_list_maps,
             %{"a" => %{"m" => %{"k" => [2, 1], "z" => []}}},
             "a",
             "m"
           ) == %{"k" => [1.0, 2.0]}

    assert Project.value(:counts_by_family, summaries, "a", "n") == %{"a" => 2, "b" => 3}

    assert Project.value(
             :merge_numeric_list_maps,
             %{"a" => %{"m" => %{"k" => [2, 1], "z" => []}}},
             "a",
             "m"
           ) == %{"k" => [1.0, 2.0]}

    assert Project.value(:counts_by_family, %{"a" => %{}}, "a", "n") == nil
  end
end
