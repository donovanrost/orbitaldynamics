defmodule Orbital.Workspace.RenameTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Orbital.Workspace.{Fixture, Rename}

  @map [
    {"OrbitalDynamics.Events", "Orbital.Events"},
    {"OrbitalDynamics.EventSearch", "Orbital.Events.Search"}
  ]

  defp tree(root) do
    Fixture.write!(root, [
      {"packages/p/lib/orbital_dynamics/events.ex",
       "defmodule OrbitalDynamics.Events do\n  def run, do: OrbitalDynamics.EventSearch.run()\nend\n"},
      {"packages/p/lib/orbital_dynamics/events/catalog.ex",
       """
       defmodule OrbitalDynamics.Events.Catalog do
         alias OrbitalDynamics.EventSearch
         def f, do: EventSearch.run()
         def name, do: "OrbitalDynamics.Events.Catalog"
       end
       """},
      {"packages/p/lib/orbital_dynamics/event_search.ex",
       "defmodule OrbitalDynamics.EventSearch do\n  def run, do: :ok\nend\n"},
      {"packages/p/lib/orbital_dynamics/events_extra.ex",
       "defmodule OrbitalDynamics.EventsExtra do\n  def run, do: OrbitalDynamics.Events.run()\nend\n"},
      {"packages/p/lib/orbital_dynamics/odd_name.ex",
       "defmodule OrbitalDynamics.Events.Other do\nend\n"},
      {"packages/p/test/orbital_dynamics/events/catalog_test.exs",
       """
       defmodule OrbitalDynamics.Events.CatalogTest do
         use ExUnit.Case
         alias OrbitalDynamics.Events.Catalog
         test "x", do: assert Catalog.f()
       end
       """},
      {"packages/p/priv/expected.json", ~s({"producer": "OrbitalDynamics.Events.Catalog"}\n)},
      {"packages/p/README.md", "Uses `OrbitalDynamics.Events`.\n"},
      {"packages/p/deps/dep/lib/x.ex", "defmodule OrbitalDynamics.Events.InDeps do\nend\n"},
      {"packages/p/mix.exs",
       "defmodule P.MixProject do\n  def application, do: [mod: {OrbitalDynamics.Events.App, []}]\nend\n"}
    ])
  end

  defp read(root, path), do: File.read!(Path.join(root, path))

  test "plans without writing, applies renames, moves files and lists strings", %{tmp_dir: root} do
    tree(root)
    plan = Rename.plan([root], @map)
    assert plan.errors == []

    # A plan changes nothing on disk.
    assert File.exists?(Path.join(root, "packages/p/lib/orbital_dynamics/events.ex"))

    counts = Rename.counts(plan)
    assert counts.files_moved == 4
    assert counts.strings_listed == 2
    assert counts.kept == 1

    :ok = Rename.apply_plan(plan)

    assert read(root, "packages/p/lib/orbital/events.ex") =~ "defmodule Orbital.Events do"
    assert read(root, "packages/p/lib/orbital/events.ex") =~ "Orbital.Events.Search.run()"

    assert read(root, "packages/p/lib/orbital/events/search.ex") =~
             "defmodule Orbital.Events.Search do"

    catalog = read(root, "packages/p/lib/orbital/events/catalog.ex")
    assert catalog =~ "alias Orbital.Events.Search, as: EventSearch"
    assert catalog =~ ~s("OrbitalDynamics.Events.Catalog")

    assert read(root, "packages/p/test/orbital/events/catalog_test.exs") =~
             "defmodule Orbital.Events.CatalogTest"

    # Siblings sharing a name prefix are untouched, in content and path.
    extra = read(root, "packages/p/lib/orbital_dynamics/events_extra.ex")
    assert extra =~ "defmodule OrbitalDynamics.EventsExtra do"
    assert extra =~ "Orbital.Events.run()"

    # Not moved: the path did not follow the module name. Rewritten in place.
    assert read(root, "packages/p/lib/orbital_dynamics/odd_name.ex") =~
             "defmodule Orbital.Events.Other"

    # mix.exs references are rewritten; deps/ and JSON data are left alone.
    assert read(root, "packages/p/mix.exs") =~ "Orbital.Events.App"
    assert read(root, "packages/p/deps/dep/lib/x.ex") =~ "OrbitalDynamics.Events.InDeps"
    assert read(root, "packages/p/priv/expected.json") =~ "OrbitalDynamics.Events.Catalog"
    assert read(root, "packages/p/README.md") =~ "`Orbital.Events`"

    # Old directories that became empty are gone.
    refute File.dir?(Path.join(root, "packages/p/lib/orbital_dynamics/events"))
    refute File.dir?(Path.join(root, "packages/p/test/orbital_dynamics"))
  end

  test "a second run changes nothing", %{tmp_dir: root} do
    tree(root)
    :ok = root |> then(&Rename.plan([&1], @map)) |> Rename.apply_plan()
    plan = Rename.plan([root], @map)
    assert %{files_changed: 0, files_moved: 0} = Rename.counts(plan)
  end

  test "a move onto an existing file aborts before anything is written", %{tmp_dir: root} do
    tree(root)
    Fixture.write!(root, [{"packages/p/lib/orbital/events.ex", "defmodule Taken do\nend\n"}])

    plan = Rename.plan([root], @map)
    assert [error] = plan.errors
    assert error =~ "which exists"
    assert read(root, "packages/p/lib/orbital_dynamics/events.ex") =~ "OrbitalDynamics.Events"
  end

  test "load_maps merges files and rejects bad ones", %{tmp_dir: root} do
    Fixture.write!(root, [
      {"a.exs", ~s([{"A", "B"}])},
      {"b.exs", ~s([{"C", "D"}])},
      {"bad.exs", ":nope"}
    ])

    assert [{"A", "B"}, {"C", "D"}] =
             Rename.load_maps([Path.join(root, "a.exs"), Path.join(root, "b.exs")])

    assert_raise Mix.Error, ~r/list of/, fn -> Rename.load_maps([Path.join(root, "bad.exs")]) end

    assert_raise Mix.Error, ~r/does not exist/, fn ->
      Rename.load_maps([Path.join(root, "none.exs")])
    end

    assert_raise Mix.Error, ~r/at least one/, fn -> Rename.load_maps([]) end
  end

  describe "mix orbital.rename" do
    setup do
      Mix.shell(Mix.Shell.Process)
      on_exit(fn -> Mix.shell(Mix.Shell.IO) end)
    end

    test "--dry-run prints a summary and writes nothing", %{tmp_dir: root} do
      tree(root)
      Fixture.write!(root, [{"map.exs", inspect(@map)}])

      Mix.Tasks.Orbital.Rename.run([
        "--map",
        Path.join(root, "map.exs"),
        "--dry-run",
        "--root",
        root,
        "--scan",
        root
      ])

      output = drain()
      assert output =~ "files moved:       4"
      assert output =~ "strings to review: 2"

      assert output =~
               "packages/p/lib/orbital_dynamics/events.ex -> packages/p/lib/orbital/events.ex"

      assert output =~ "Dry run"
      assert File.exists?(Path.join(root, "packages/p/lib/orbital_dynamics/events.ex"))
    end

    test "applies when not a dry run", %{tmp_dir: root} do
      tree(root)
      Fixture.write!(root, [{"map.exs", inspect(@map)}])

      Mix.Tasks.Orbital.Rename.run([
        "--map",
        Path.join(root, "map.exs"),
        "--root",
        root,
        "--scan",
        root
      ])

      assert File.exists?(Path.join(root, "packages/p/lib/orbital/events.ex"))
    end
  end

  defp drain(acc \\ "") do
    receive do
      {:mix_shell, :info, [message]} -> drain(acc <> message <> "\n")
      {:mix_shell, :error, [message]} -> drain(acc <> message <> "\n")
    after
      0 -> acc
    end
  end
end
