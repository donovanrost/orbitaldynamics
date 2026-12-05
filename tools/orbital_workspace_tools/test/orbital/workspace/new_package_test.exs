defmodule Orbital.Workspace.NewPackageTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Orbital.Workspace.{Fixture, NewPackage, Packages}

  @registry """
  [
    {:orbital_a, deps: []},
    {:orbital_b, deps: [:orbital_a]},
    {:orbital_mission_analysis, deps: [:orbital_b]},
    {:orbital_z, deps: [:orbital_a]}
  ]
  """

  defp workspace(root) do
    Fixture.packages!(root, orbital_a: [], orbital_b: [:orbital_a])
    Fixture.write!(root, [{"packages.exs", @registry}])
    root
  end

  test "generates the package files for a planned package", %{tmp_dir: root} do
    workspace(root)
    created = NewPackage.create(root, "orbital_mission_analysis", deps: ["orbital_b"])

    assert "packages/orbital_mission_analysis/mix.exs" in created
    assert "packages/orbital_mission_analysis/lib/orbital/mission_analysis.ex" in created

    dir = Path.join(root, "packages/orbital_mission_analysis")
    mix_exs = File.read!(Path.join(dir, "mix.exs"))
    assert mix_exs =~ "defmodule OrbitalMissionAnalysis.MixProject"
    assert mix_exs =~ ~s(elixir: "~> 1.19")
    assert mix_exs =~ ~s({:orbital_b, path: "../orbital_b"})
    assert mix_exs =~ "only: [:dev, :test]"
    assert mix_exs =~ ~s(precommit: ["cmd ../../tools/gate orbital_mission_analysis"])
    assert mix_exs =~ ~s("test.fast": ["test --exclude exhaustive --exclude integration"])
    assert mix_exs =~ "workspace: [tags: [:library]]"

    assert File.read!(Path.join(dir, "lib/orbital/mission_analysis.ex")) =~
             "defmodule Orbital.MissionAnalysis do\n  @moduledoc"

    assert File.read!(Path.join(dir, "layers.exs")) =~
             ~s({:mission_analysis, [paths: ["orbital/mission_analysis"]]})

    assert File.read!(Path.join(dir, "test/test_helper.exs")) == "ExUnit.start()\n"
    assert File.regular?(Path.join(dir, ".formatter.exs"))
    assert File.regular?(Path.join(dir, "README.md"))

    # The generated mix.exs and layers.exs are valid Elixir, and the dependency is seen.
    assert {_, _} = Code.eval_file(Path.join(dir, "layers.exs"))
    Code.string_to_quoted!(mix_exs)
    assert [%{to: :orbital_b}] = Packages.discover(root).orbital_mission_analysis.edges
  end

  test "an unplanned package is registered in sorted position", %{tmp_dir: root} do
    workspace(root)
    Fixture.packages!(root, orbital_a: [], orbital_b: [:orbital_a], orbital_z: [:orbital_a])
    NewPackage.create(root, "orbital_c", deps: ["orbital_a", "orbital_b"])

    lines = root |> Path.join("packages.exs") |> File.read!() |> String.split("\n")
    names = for line <- lines, [_, n] <- [Regex.run(~r/^  \{:([a-z_]+),/, line)], do: n
    assert names == Enum.sort(names)
    assert "orbital_c" in names
    assert %{orbital_c: %{deps: [:orbital_a, :orbital_b]}} = Packages.load_registry(root)
  end

  test "--dev-only registers a dev-only entry", %{tmp_dir: root} do
    workspace(root)
    NewPackage.create(root, "orbital_bench", deps: ["orbital_a"], dev_only: true)
    assert %{orbital_bench: %{dev_only: true}} = Packages.load_registry(root)

    assert File.read!(Path.join(root, "packages/orbital_bench/mix.exs")) =~
             "[:library, :dev_only]"
  end

  test "dependencies the planned entry does not allow are refused", %{tmp_dir: root} do
    workspace(root)
    Fixture.packages!(root, orbital_a: [], orbital_b: [:orbital_a], orbital_z: [:orbital_a])

    assert_raise Mix.Error,
                 ~r/does not allow orbital_mission_analysis to depend on orbital_z/,
                 fn ->
                   NewPackage.create(root, "orbital_mission_analysis", deps: ["orbital_z"])
                 end
  end

  test "bad names, existing packages and unknown dependencies are refused", %{tmp_dir: root} do
    workspace(root)
    assert_raise Mix.Error, ~r/must look like/, fn -> NewPackage.create(root, "Bad Name") end
    assert_raise Mix.Error, ~r/already exists/, fn -> NewPackage.create(root, "orbital_a") end

    assert_raise Mix.Error, ~r/no directory/, fn ->
      NewPackage.create(root, "orbital_c", deps: ["ghost"])
    end
  end

  test "namespace/1 camelizes the package name" do
    assert NewPackage.namespace("orbital_mission_analysis") == "Orbital.MissionAnalysis"
    assert NewPackage.namespace("orbital_link") == "Orbital.Link"
  end
end
