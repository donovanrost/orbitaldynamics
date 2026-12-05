defmodule Orbital.Lineage.MatchTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Match

  test "maps are conjunctions, lists alternatives, keys may be lists or paths" do
    risk = %{"type" => "gap", "scope" => "x", "n" => 3, "nested" => %{"c" => "k"}, "maybe" => nil}

    assert Match.holds?(%{"type" => "gap", "scope" => "x"}, risk)
    refute Match.holds?(%{"type" => "gap", "scope" => "y"}, risk)
    assert Match.holds?([%{"scope" => "y"}, %{"scope" => "x"}], risk)
    refute Match.holds?([], risk)
    assert Match.holds?(%{["risk_type", "type"] => "gap"}, risk)
    assert Match.holds?(%{{:path, ["nested", "c"]} => "k"}, risk)
    refute Match.holds?(%{{:path, ["nested", "c", "d"]} => "k"}, risk)
    assert Match.holds?(%{"maybe" => :present}, Map.put(risk, "maybe", nil))
    refute Match.holds?(%{"absent" => :present}, risk)
    refute Match.holds?(%{"type" => "gap"}, :not_a_map)
  end

  test "matchers" do
    risk = %{
      "s" => "has_gap_inside",
      "l" => ["contact_a", "other"],
      "m" => %{},
      "z" => 0,
      "f" => "2.5"
    }

    assert Match.holds?(%{"s" => {:in, ["has_gap_inside"]}}, risk)
    assert Match.holds?(%{"s" => {:not_in, ["x"]}}, risk)
    assert Match.holds?(%{"s" => {:contains, "gap"}}, risk)
    refute Match.holds?(%{"l" => {:contains, "gap"}}, risk)
    assert Match.holds?(%{"l" => {:any_prefix, "contact"}}, risk)
    refute Match.holds?(%{"l" => {:any_prefix, "none"}}, risk)
    assert Match.holds?(%{"l" => {:member, "other"}}, risk)
    assert Match.holds?(%{"s" => {:member, "has_gap_inside"}}, risk)
    refute Match.holds?(%{"l" => {:member, "nope"}}, risk)
    assert Match.holds?(%{"m" => :map}, risk)
    assert Match.holds?(%{"z" => {:numeric_not_in, [nil, 0.0]}}, risk)
    refute Match.holds?(%{"z" => {:numeric_not_in, [nil, 0]}}, risk)
    assert Match.holds?(%{"f" => {:numeric_not_in, [nil, 0.0]}}, risk)
    refute Match.holds?(%{"absent" => {:numeric_not_in, [nil, 0.0]}}, risk)
  end

  test "combinators, references and functions" do
    table = %{a: %{"x" => 1}, b: %{"y" => 2}}
    map = %{"x" => 1, "y" => 3}

    assert Match.holds?({:ref, :a}, map, table)
    assert Match.holds?({:not, {:ref, :b}}, map, table)
    refute Match.holds?({:all, [{:ref, :a}, {:ref, :b}]}, map, table)
    assert Match.holds?({:fun, &(&1["y"] == 3)}, map)
  end
end
