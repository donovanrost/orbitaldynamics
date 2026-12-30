defmodule Orbital.Workspace.GateTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Orbital.Workspace.{Fixture, Gate, Packages}

  defp discovered(root, graph) do
    Fixture.packages!(root, graph, Enum.map(graph, fn {name, _} -> {name, deps: :any} end))

    Fixture.write!(root, [
      {"apps/orbital_app/mix.exs", Fixture.mix_exs(:orbital_app, [])}
    ])

    Packages.discover(root)
  end

  @graph [
    orbital_foundation: [],
    orbital_planning: [:orbital_foundation],
    orbital_dynamics: [:orbital_foundation, :orbital_planning],
    orbital_other: []
  ]

  test "selects the named packages plus dependents in dependency order", %{tmp_dir: root} do
    found = discovered(root, @graph)

    assert Gate.select(found, ["orbital_foundation"]) == [
             :orbital_foundation,
             :orbital_planning,
             :orbital_dynamics
           ]

    assert Gate.select(found, ["orbital_planning"]) == [:orbital_planning, :orbital_dynamics]
    assert Gate.select(found, ["orbital_dynamics"]) == [:orbital_dynamics]
  end

  test "dependents are transitive and ordering puts dependencies first", %{tmp_dir: root} do
    graph = [z: [], y: [:z], x: [:y], w: [:z, :x]]
    found = discovered(root, graph)
    assert Gate.select(found, ["z"]) == [:z, :y, :x, :w]
  end

  test "--no-dependents selects only the named packages", %{tmp_dir: root} do
    found = discovered(root, @graph)

    assert Gate.select(found, ["orbital_planning", "orbital_other"], dependents: false) == [
             :orbital_other,
             :orbital_planning
           ]
  end

  test "the orbital_ prefix is optional and unknown or app names raise", %{tmp_dir: root} do
    found = discovered(root, @graph)
    assert Gate.select(found, ["other"]) == [:orbital_other]
    assert_raise Mix.Error, ~r/unknown package "nope"/, fn -> Gate.select(found, ["nope"]) end
    assert_raise Mix.Error, ~r/unknown package/, fn -> Gate.select(found, ["orbital_app"]) end
  end

  test "dependent apps are excluded from the selection", %{tmp_dir: root} do
    found = discovered(root, @graph)

    Fixture.write!(root, [
      {"apps/orbital_app/mix.exs", Fixture.mix_exs(:orbital_app, [:orbital_foundation])}
    ])

    found = Map.merge(found, Packages.discover(root))
    assert :orbital_app not in Gate.select(found, ["orbital_foundation"])
  end

  test "cargo checks discover all standalone mains under the supplied root", %{tmp_dir: root} do
    Fixture.write!(root, [
      {"examples/new_consumer/src/main.rs", ""},
      {"examples/astro_consumer/src/main.rs", ""},
      {"examples/other/src/main.rs", ""},
      {"examples/new_consumer/src/lib.rs", ""}
    ])

    assert [fmt, consumers, lint, docs] = Gate.plan(root, %{}, [], cargo: true)
    assert [fmt.cmd, lint.cmd, docs.cmd] == ~w(cargo cargo cargo)
    assert consumers.dir == root
    assert consumers.cmd == "rustfmt"

    assert consumers.args ==
             ~w(--edition 2024 --check examples/astro_consumer/src/main.rs examples/new_consumer/src/main.rs)

    assert Gate.plan(root, %{}, []) == []
  end

  test "plan runs the four steps per package then the workspace check", %{tmp_dir: root} do
    found = discovered(root, @graph)
    selected = Gate.select(found, ["orbital_planning"])
    steps = Gate.plan(root, found, selected)

    assert Enum.map(steps, & &1.label) == [
             "orbital_planning: compile",
             "orbital_planning: format",
             "orbital_planning: tests compile",
             "orbital_planning: layers",
             "orbital_dynamics: compile",
             "orbital_dynamics: format",
             "orbital_dynamics: tests compile",
             "orbital_dynamics: layers",
             "workspace: packages"
           ]

    [compile, format, tests, layers | _] = steps
    assert compile.args == ["compile", "--force", "--warnings-as-errors"]
    assert format.args == ["format", "--check-formatted"]
    assert tests.args == ["test", "--exclude", "test", "--warnings-as-errors"]
    assert layers.args == ["orbital.layers"]
    assert compile.dir == Path.join(root, "packages/orbital_planning")
  end

  test "run stops at the first failure and the summary says what failed" do
    steps = for n <- 1..4, do: %{label: "step #{n}", dir: ".", cmd: "x", args: []}
    runner = fn %{label: label} -> if label == "step 3", do: 2, else: 0 end

    assert {:error, results} = Gate.run(steps, runner)
    assert Enum.map(results, & &1.step.label) == ["step 1", "step 2", "step 3"]

    summary = Gate.summary(:error, results, steps)
    assert summary =~ "PASS  step 1"
    assert summary =~ "FAIL  step 3"
    assert summary =~ "GATE FAIL: step 3 exited 2; 1 step(s) not run"
  end

  test "an empty gate plan reports success" do
    assert Gate.summary(:ok, [], []) =~ "GATE PASS: 0 steps in 0.0s"
  end

  test "run returns ok when every step passes" do
    steps = for n <- 1..2, do: %{label: "step #{n}", dir: ".", cmd: "x", args: []}
    assert {:ok, results} = Gate.run(steps, fn _ -> 0 end)
    assert Gate.summary(:ok, results, steps) =~ "GATE PASS: 2 steps"
  end

  test "run_step runs a real process in its directory", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "marker"), "")

    ExUnit.CaptureIO.capture_io(fn ->
      assert Gate.run_step(%{label: "ls", dir: dir, cmd: "ls", args: ["marker"]}) == 0
      assert Gate.run_step(%{label: "ls", dir: dir, cmd: "ls", args: ["missing"]}) != 0
      assert Gate.run_step(%{label: "none", dir: dir, cmd: "no-such-cmd", args: []}) == 127
    end)
  end
end
