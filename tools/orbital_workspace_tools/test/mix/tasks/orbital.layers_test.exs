defmodule Mix.Tasks.Orbital.LayersTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Orbital.Layers

  @layers [
    {:core, [paths: ["orbital_dynamics/vector3", "orbital_dynamics/frame"]]},
    {:analysis, [paths: ["orbital_dynamics/event_search", "orbital_dynamics/events"]]},
    {:top, [paths: ["orbital_dynamics/schema", "orbital_dynamics/contracts", "mix"]]}
  ]

  test "allows dependencies within a layer and downward" do
    edges = [
      {"lib/orbital_dynamics/frame.ex", "lib/orbital_dynamics/vector3.ex"},
      {"lib/orbital_dynamics/events/catalog.ex", "lib/orbital_dynamics/event_search.ex"},
      {"lib/mix/tasks/orbital_dynamics.events.demo.ex", "lib/orbital_dynamics/events/catalog.ex"}
    ]

    assert Layers.violations(@layers, edges) == []
  end

  test "reports a dependency on a higher layer" do
    edges = [{"lib/orbital_dynamics/frame.ex", "lib/orbital_dynamics/event_search/source.ex"}]

    assert [
             "upward dependency: lib/orbital_dynamics/frame.ex (core) -> " <>
               "lib/orbital_dynamics/event_search/source.ex (analysis)"
           ] = Layers.violations(@layers, edges)
  end

  test "reports lib files that belong to no layer" do
    edges = [{"lib/orbital_dynamics/unlisted.ex", "lib/orbital_dynamics/vector3.ex"}]

    assert ["unassigned file: lib/orbital_dynamics/unlisted.ex" <> _hint] =
             Layers.violations(@layers, edges)
  end

  test "uses the longest matching path prefix" do
    layers = [
      {:low, [paths: ["orbital_dynamics/result_set"]]},
      {:high, [paths: ["orbital_dynamics/result_set/artifact", "orbital_dynamics/schema"]]}
    ]

    edges = [
      {"lib/orbital_dynamics/result_set/artifact.ex", "lib/orbital_dynamics/result_set.ex"},
      {"lib/orbital_dynamics/result_set/report.ex", "lib/orbital_dynamics/result_set/artifact.ex"}
    ]

    assert [
             "upward dependency: lib/orbital_dynamics/result_set/report.ex (low) -> " <>
               "lib/orbital_dynamics/result_set/artifact.ex (high)"
           ] = Layers.violations(layers, edges)
  end

  test "reports namespace cycles within each layer" do
    analysis_cycle = [
      {"lib/orbital_dynamics/events/catalog.ex", "lib/orbital_dynamics/event_search.ex"},
      {"lib/orbital_dynamics/event_search.ex", "lib/orbital_dynamics/events/products.ex"}
    ]

    top_cycle = [
      {"lib/orbital_dynamics/schema.ex", "lib/orbital_dynamics/contracts.ex"},
      {"lib/orbital_dynamics/contracts/inference.ex", "lib/orbital_dynamics/schema/report.ex"}
    ]

    assert [
             "namespace cycle in layer analysis: event_search <-> events",
             "namespace cycle in layer top: contracts <-> schema"
           ] = Layers.violations(@layers, analysis_cycle ++ top_cycle)
  end

  test "every package's layers.exs declares named layers with path lists" do
    root = Orbital.Workspace.Repo.root!()
    files = Path.wildcard(Path.join([root, "packages", "*", "layers.exs"]))
    assert files != []

    for file <- files do
      assert {layers, _binding} = Code.eval_file(file)
      assert Enum.all?(layers, fn {name, opts} -> is_atom(name) and is_list(opts[:paths]) end)
    end
  end
end
