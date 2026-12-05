defmodule Orbital.Lineage.AggregateTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Aggregate

  test "counts and numbers" do
    assert Aggregate.merge(:sum_count, [2, nil, "3", -1, 1.2]) == 7
    assert Aggregate.merge(:sum_count_or_nil, [nil, 0]) == nil
    assert Aggregate.merge(:sum_number, [1, "2.5", :x]) == 3.5
    assert Aggregate.merge(:sum_number, [nil]) == nil
    assert Aggregate.merge(:min_number, [nil, 3, 2]) == 2
  end

  test "maps are merged per key and empty results are nil" do
    assert Aggregate.merge(:count_maps, [%{"a" => 1}, nil, %{"a" => 2, "b" => 1}]) ==
             %{"a" => 3, "b" => 1}

    assert Aggregate.merge(:count_maps, [nil, %{}]) == nil

    assert Aggregate.merge(:numeric_maps, [%{"a" => 1}, %{"a" => "1.5", "b" => :x}]) == %{
             "a" => 2.5
           }

    assert Aggregate.merge(:string_lists, [%{a: ["x", nil]}, %{"a" => ["y", "x"]}]) ==
             %{"a" => ["x", "y"]}

    assert Aggregate.merge(:nested_string_lists, [
             %{"east" => %{"g1" => ["a"]}},
             %{"east" => %{"g1" => ["b"], "g2" => ["c"]}}
           ]) == %{"east" => %{"g1" => ["a", "b"], "g2" => ["c"]}}

    assert Aggregate.merge(:numeric_lists, [%{"a" => [2, "1"]}, %{"a" => [1, 3]}, %{"b" => []}]) ==
             %{"a" => [1.0, 2.0, 3.0]}
  end

  test "string lists are sorted, de-duplicated and blank-free" do
    assert Aggregate.merge(:strings, [["b", "a", ""], nil, ["a", :c]]) == ["a", "b", "c"]
    assert Aggregate.merge(:strings, [[], nil]) == nil
    assert Aggregate.merge(:numbers, [[3, [1]], nil, "2"]) == [1.0, 2.0, 3.0]
  end

  test "fields applies readers and drops nil results" do
    items = [%{"n" => 1, "ids" => ["a"]}, %{"n" => 2, "ids" => ["b"]}]

    assert Aggregate.fields(items, [
             {"count", :sum_count, & &1["n"]},
             {"ids", :strings, & &1["ids"]},
             {"missing", :count_maps, fn _ -> nil end}
           ]) == %{"count" => 3, "ids" => ["a", "b"]}
  end

  test "token frequencies normalise values" do
    assert Aggregate.token_frequencies([" Not-Ready ", "not ready", nil, ""]) == %{
             "not_ready" => 2
           }

    assert Aggregate.token_frequencies([nil]) == nil
  end

  test "fields reader shorthands" do
    items = [
      %{"n" => 1, "status" => "Ok", "rows" => [%{"k" => "A b", "id" => "x"}, %{"k" => "a_b"}]},
      %{"n" => "2", "status" => "ok", "rows" => []}
    ]

    assert Aggregate.fields(items, [
             {"n", :sum_count, "n"},
             {"status_counts", :count_maps, {:token, "status"}},
             {"k_counts", :count_maps, {:rows_token, "k"}},
             {"ids", :strings, {:rows, "id"}}
           ]) == %{
             "n" => 3,
             "status_counts" => %{"ok" => 2},
             "k_counts" => %{"a_b" => 2},
             "ids" => ["x"]
           }
  end

  test "or_empty kinds, token lists and tables" do
    assert Aggregate.merge({:or_empty, :strings}, [nil]) == []
    assert Aggregate.merge({:or_empty, :count_maps}, [nil]) == %{}
    assert Aggregate.merge({:or_empty, :strings}, [["b", "a"]]) == ["a", "b"]

    items = [%{"ids" => ["A 1", "a_1"], "n" => 2}, %{"ids" => "b", "n" => 1}]

    specs =
      Aggregate.table([count: "n", count: {"m", "n"}, tokens: "ids"], %{
        count: {:sum_count, fn item, key -> item[key] end},
        tokens:
          {:count_maps, fn item, key -> Aggregate.token_frequencies(List.wrap(item[key])) end}
      })

    assert Aggregate.fields(items, specs) == %{
             "n" => 3,
             "m" => 3,
             "ids" => %{"a_1" => 2, "b" => 1}
           }

    assert Aggregate.fields(items, [{"ids", :count_maps, {:tokens, "ids"}}]) ==
             %{"ids" => %{"a_1" => 2, "b" => 1}}
  end
end
