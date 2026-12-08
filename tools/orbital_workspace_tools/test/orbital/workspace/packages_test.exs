defmodule Orbital.Workspace.PackagesTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Orbital.Workspace.{Fixture, Packages}

  @registry [
    {:a, deps: []},
    {:b, deps: [:a]},
    {:c, deps: [:b]},
    {:d, deps: [:a]},
    {:dev, dev_only: true, deps: :any},
    {:old, legacy: true, deps: [:a]},
    {:top, deps: :runtime}
  ]

  defp check(root, graph, registry \\ @registry, opts \\ []) do
    Fixture.packages!(root, graph, registry)
    Packages.check(Packages.load_registry(root), Packages.discover(root), opts)
  end

  test "parse_path_deps reads path deps, options and ignores comments", _ do
    text = """
    defp deps do
      [
        {:nx, "~> 0.11"},
        # {:ignored, path: "../ignored"},
        {:a, path: "../a"},
        {:tools, path: "../../tools/t", only: [:dev, :test], runtime: false},
        {:exla, "~> 0.11", optional: true}
      ]
    end
    """

    assert [{:a, "../a", nil}, {:tools, "../../tools/t", "[:dev, :test]"}] =
             Packages.parse_path_deps(text)
  end

  test "a graph within the table passes", %{tmp_dir: root} do
    result = check(root, a: [], b: [:a], c: [:b], top: [:a, :b, :c])
    assert result == %{errors: [], warnings: []}
  end

  test "direct dependencies may reach anything in the transitive closure", %{tmp_dir: root} do
    assert %{errors: []} = check(root, a: [], b: [:a], c: [:b, :a])
  end

  test "a disallowed dependency fails and names the allowed set", %{tmp_dir: root} do
    assert %{errors: [error]} = check(root, a: [], b: [:a], d: [:a, :b])
    assert error =~ "d may not depend on b"
    assert error =~ "allowed: a"
  end

  test "cycles fail", %{tmp_dir: root} do
    registry = [{:x, deps: [:y]}, {:y, deps: [:x]}]
    assert %{errors: errors} = check(root, [x: [:y], y: [:x]], registry)
    assert Enum.any?(errors, &(&1 == "dependency cycle among: x, y"))
  end

  test "packages missing from packages.exs only warn", %{tmp_dir: root} do
    result = check(root, a: [], stray: [:a])
    assert result.errors == []
    assert result.warnings == ["stray is not listed in packages.exs"]
  end

  test "dependencies missing from packages.exs warn", %{tmp_dir: root} do
    registry = [{:a, deps: [:b]}]
    result = check(root, [a: [:b], b: []], registry)
    assert result.errors == []
    assert "a depends on b, which is not listed in packages.exs" in result.warnings
  end

  test "planned packages without a directory are ignored", %{tmp_dir: root} do
    assert %{errors: [], warnings: []} = check(root, a: [])
  end

  test "legacy packages may use any non-legacy runtime package", %{tmp_dir: root} do
    assert %{errors: []} = check(root, a: [], b: [:a], old: [:a, :b])
    assert %{errors: [error]} = check(root, a: [], old: [:a], c: [:old])
    assert error =~ "c may not depend on old"
  end

  test "transitional edges are allowed, warn when unused, and fail --strict", %{tmp_dir: root} do
    registry = [
      {:a, deps: []},
      {:old, legacy: false, deps: []},
      {:b, deps: [:a], transitional: [{:old, "removed when the planning split lands"}]}
    ]

    assert %{errors: [], warnings: []} = check(root, [a: [], old: [], b: [:a, :old]], registry)

    assert %{errors: [], warnings: [unused]} = check(root, [a: [], old: [], b: [:a]], registry)
    assert unused =~ "transitional edge b -> old is unused"

    assert %{errors: errors} =
             check(root, [a: [], old: [], b: [:a, :old]], registry, strict: true)

    assert "transitional edge b -> old remains (removed when the planning split lands)" in errors
  end

  test "--strict fails on legacy entries and unlisted packages", %{tmp_dir: root} do
    assert %{errors: errors} = check(root, [a: [], old: [:a], stray: []], @registry, strict: true)
    assert "legacy entry old remains" in errors
    assert "stray is not listed in packages.exs" in errors
  end

  test "dev-only packages need only: [:dev, :test]", %{tmp_dir: root} do
    assert %{errors: [error]} = check(root, a: [], dev: [:a], b: [:a, :dev])
    assert error =~ "dev-only package dev"

    graph = [a: [], dev: [:a], b: [:a, dev: "only: [:dev, :test]"]]
    assert %{errors: []} = check(root, graph)
  end

  test "dev-only packages may depend on anything", %{tmp_dir: root} do
    assert %{errors: []} = check(root, a: [], b: [:a], c: [:b], dev: [:c, :a])
  end

  test "path dependencies outside packages/ are ignored", %{tmp_dir: root} do
    Fixture.packages!(root, [a: [], b: [:a]], @registry)

    Fixture.write!(root, [
      {"packages/b/mix.exs",
       Fixture.mix_exs(:b, [:a])
       |> String.replace(
         "{:a, path: \"../a\"}",
         "{:a, path: \"../a\"}, {:tools, path: \"../../tools/t\"}"
       )}
    ])

    discovered = Packages.discover(root)
    assert [%{to: :a}] = discovered.b.edges
  end

  test "load_registry rejects malformed entries", %{tmp_dir: root} do
    Fixture.write!(root, [{"packages.exs", "[{:a, deps: [], bogus: 1}]\n"}])
    assert_raise Mix.Error, ~r/unknown options/, fn -> Packages.load_registry(root) end

    Fixture.write!(root, [{"packages.exs", "[{:a, deps: []}, {:a, deps: []}]\n"}])
    assert_raise Mix.Error, ~r/duplicate/, fn -> Packages.load_registry(root) end
  end

  test "mermaid draws solid, dashed and legacy nodes", %{tmp_dir: root} do
    Fixture.packages!(root, [a: [], old: [:a], dev: [:a], b: [:a, dev: "only: :dev"]], @registry)
    registry = Packages.load_registry(root)
    graph = Packages.mermaid(registry, Packages.discover(root))
    assert graph =~ "graph TD"
    assert graph =~ "old[[old]]"
    assert graph =~ "dev{{dev}}"
    assert graph =~ "b --> a"
    assert graph =~ "b -.-> dev"
  end

  test "dot, text and focus render the same graph", %{tmp_dir: root} do
    Fixture.packages!(root, [a: [], b: [:a], c: [:b], other: [], dev: [:a]], @registry)
    registry = Packages.load_registry(root)
    discovered = Packages.discover(root)

    dot = Packages.dot(registry, discovered)
    assert dot =~ "digraph orbital {"
    assert dot =~ "b -> a;"
    assert dot =~ "dev [shape=hexagon];"

    assert Packages.text(discovered) =~ "c: b\n"
    assert Packages.text(discovered) =~ "other: -\n"

    focused = Packages.focus(discovered, ["b"])
    assert focused |> Map.keys() |> Enum.sort() == [:a, :b, :c]
    assert focused[:c].edges == [%{to: :b, only: nil}]

    assert_raise Mix.Error, ~r/unknown project/, fn -> Packages.focus(discovered, ["nope"]) end
  end

  describe "the real workspace" do
    test "packages.exs passes on the current tree" do
      root = Orbital.Workspace.Repo.root!()
      result = Packages.check(Packages.load_registry(root), Packages.discover(root))
      assert result.errors == []
    end

    test "packages.exs entries are sorted, one package per entry" do
      root = Orbital.Workspace.Repo.root!()
      names = root |> Packages.load_registry() |> Map.keys()
      lines = root |> Path.join("packages.exs") |> File.read!() |> String.split("\n")

      listed =
        for line <- lines, [_, name] <- [Regex.run(~r/^  \{:([a-z0-9_]+),/, line)], do: name

      assert listed == Enum.sort(listed)
      assert length(listed) == length(names)
    end
  end
end
