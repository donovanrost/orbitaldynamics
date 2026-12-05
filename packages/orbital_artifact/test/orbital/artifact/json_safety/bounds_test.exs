defmodule Orbital.Artifact.JsonSafety.BoundsTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.JsonSafety.{Bounds, Issue, PublicFields}

  test "integer and number bounds" do
    assert Bounds.integer?(9_007_199_254_740_991)
    refute Bounds.integer?(9_007_199_254_740_992)
    assert Bounds.number?(1.5)
    refute Bounds.number?("1")
    refute Bounds.number?(-9_007_199_254_740_992)
  end

  test "binary checks size and utf8" do
    assert {:ok, "abc"} = Bounds.binary("abc", 3)
    assert {:error, :oversize} = Bounds.binary("abcd", 3)
    assert {:error, :invalid_utf8} = Bounds.binary(<<255>>, 3)
  end

  test "list_items reports oversize and improper lists" do
    assert {:ok, [1, 2]} = Bounds.list_items([1, 2], 2)
    assert {:oversize, [1, 2]} = Bounds.list_items([1, 2, 3], 2)
    assert {:improper, [1]} = Bounds.list_items([1 | 2], 4)
    assert {:improper, []} = Bounds.list_items(:x, 2)
    assert Bounds.length_of([1, 2, 3]) == 3
    assert Bounds.key_form(:a) == :atom
    assert Bounds.key_form("a") == :string
    assert Bounds.key_form(1) == :other
  end

  test "issue builder omits absent fields" do
    assert Issue.new("r", "p") == %{"reason" => "r", "path" => "p"}
    assert Issue.new("r", "p", "d", %{"a" => 1})["detail"] == "d"
    assert Issue.maybe([], false, "r", "p") == []
    assert [%{"reason" => "r"}] = Issue.maybe([], true, "r", "p")
  end

  test "public field lookup handles aliases and oversize maps" do
    assert {:ok, 1} = PublicFields.fetch(%{"a" => 1}, "a", 4)
    assert {:ok, 1} = PublicFields.fetch(%{a: 1}, "a", 4)
    assert {:alias_collision, "a"} = PublicFields.fetch(%{"a" => 1, a: 2}, "a", 4)
    assert :missing = PublicFields.fetch(%{b: 1}, "a", 4)
    assert :missing = PublicFields.fetch(:nope, "a", 4)

    big = Map.new(1..10, &{"k#{&1}", &1}) |> Map.put(:a, 7)
    assert {:ok, 7} = PublicFields.fetch(big, "a", 4)
    assert {:alias_collision, "a"} = PublicFields.fetch(Map.put(big, "a", 1), "a", 4)
    assert PublicFields.get(%{}, "a", 4, :d) == :d
    refute PublicFields.present?(%{}, "a", 4)
  end
end
