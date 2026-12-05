defmodule Orbital.Workspace.Rename.EngineTest do
  use ExUnit.Case, async: true

  alias Orbital.Workspace.Rename.Engine

  @map Engine.build_map([
         {"OrbitalDynamics.Events", "Orbital.Events"},
         {"OrbitalDynamics.EventSearch", "Orbital.Events.Search"},
         {"OrbitalDynamics.Study.Manifest", "Orbital.Studies.Manifest"}
       ])

  defp rewrite(source, kind \\ :elixir), do: Engine.rewrite(source, kind, @map)
  defp out(source), do: rewrite(source).output

  describe "map_name/2" do
    test "renames the module and everything beneath it, never siblings with a shared prefix" do
      assert Engine.map_name(@map, "OrbitalDynamics.Events") == "Orbital.Events"

      assert Engine.map_name(@map, "OrbitalDynamics.Events.Catalog.V1") ==
               "Orbital.Events.Catalog.V1"

      assert Engine.map_name(@map, "OrbitalDynamics.EventsExtra") == "OrbitalDynamics.EventsExtra"

      assert Engine.map_name(@map, "OrbitalDynamics.EventSearchable") ==
               "OrbitalDynamics.EventSearchable"

      assert Engine.map_name(@map, "OrbitalDynamics") == "OrbitalDynamics"
    end

    test "the longest prefix wins and names are renamed once" do
      map =
        Engine.build_map([
          {"A", "B"},
          {"A.Special", "C.Special"},
          {"B", "D"}
        ])

      assert Engine.map_name(map, "A.Special.X") == "C.Special.X"
      assert Engine.map_name(map, "A.Other") == "B.Other"
      assert Engine.map_name(map, "B.Other") == "D.Other"
    end

    test "conflicting mappings and bad names are rejected" do
      assert_raise Mix.Error, ~r/conflicting/, fn ->
        Engine.build_map([{"A", "B"}, {"A", "C"}])
      end

      assert_raise Mix.Error, ~r/not a module name/, fn -> Engine.build_map([{"a.b", "C"}]) end
    end
  end

  describe "code references" do
    test "rewrites qualified references in every position" do
      source = """
      defmodule Consumer do
        @behaviour OrbitalDynamics.Events.Detector
        use OrbitalDynamics.Events.Macros, option: 1
        import OrbitalDynamics.EventSearch, only: [find: 2]
        require OrbitalDynamics.Events.Log

        @type t :: %OrbitalDynamics.Events.Event{} | OrbitalDynamics.Events.t()

        def run(x) do
          f = &OrbitalDynamics.Events.Catalog.fetch/1
          %OrbitalDynamics.Events.Event{} = OrbitalDynamics.EventSearch.run(x, f)
          Elixir.OrbitalDynamics.Events.other()
        end
      end
      """

      result = rewrite(source)

      assert result.output == """
             defmodule Consumer do
               @behaviour Orbital.Events.Detector
               use Orbital.Events.Macros, option: 1
               import Orbital.Events.Search, only: [find: 2]
               require Orbital.Events.Log

               @type t :: %Orbital.Events.Event{} | Orbital.Events.t()

               def run(x) do
                 f = &Orbital.Events.Catalog.fetch/1
                 %Orbital.Events.Event{} = Orbital.Events.Search.run(x, f)
                 Elixir.Orbital.Events.other()
               end
             end
             """

      assert result.refs == 10
    end

    test "never touches siblings that share a name prefix" do
      source =
        "OrbitalDynamics.EventsExtra.run(OrbitalDynamics.EventSearchable)\nOrbitalDynamics.Eventsx\n"

      assert out(source) == source
    end

    test "leaves module-like text in strings alone and lists it" do
      source = """
      x = "OrbitalDynamics.Events.Catalog"
      y = "Elixir.OrbitalDynamics.Events"
      z = "uses OrbitalDynamics.Events here"
      w = "OrbitalDynamics.Study.Other"
      """

      result = rewrite(source)
      assert result.output == source

      assert [
               %{line: 1, kind: :exact, text: "OrbitalDynamics.Events.Catalog"},
               %{line: 2, kind: :exact, text: "Elixir.OrbitalDynamics.Events"},
               %{line: 3, kind: :embedded}
             ] = result.strings
    end

    test "rewrites comments and docs but not other strings" do
      source = """
      defmodule M do
        @moduledoc \"\"\"
        Wraps `OrbitalDynamics.Events.Catalog.fetch/1`.
        \"\"\"
        # See OrbitalDynamics.EventSearch
        @doc "Calls OrbitalDynamics.Events"
        def x, do: "OrbitalDynamics.Events"
      end
      """

      result = rewrite(source)
      assert result.output =~ "`Orbital.Events.Catalog.fetch/1`"
      assert result.output =~ "# See Orbital.Events.Search"
      assert result.output =~ ~s(@doc "Calls Orbital.Events")
      assert result.output =~ ~s(def x, do: "OrbitalDynamics.Events")
      assert [%{line: 7, kind: :exact}] = result.strings
    end

    test "rewrites code inside string interpolation" do
      assert out(~S|x = "n=#{OrbitalDynamics.Events.count()} OrbitalDynamics.Events"|) ==
               ~S|x = "n=#{Orbital.Events.count()} OrbitalDynamics.Events"|
    end
  end

  describe "aliases" do
    test "plain alias keeps short references valid" do
      source = """
      alias OrbitalDynamics.Events.Catalog
      Catalog.fetch()
      """

      assert out(source) == """
             alias Orbital.Events.Catalog
             Catalog.fetch()
             """
    end

    test "adds as: when the last name segment changes" do
      source = """
      alias OrbitalDynamics.EventSearch
      EventSearch.run()
      """

      assert out(source) == """
             alias Orbital.Events.Search, as: EventSearch
             EventSearch.run()
             """
    end

    test "alias with explicit as: only renames the module" do
      source = """
      alias OrbitalDynamics.EventSearch, as: Search
      alias OrbitalDynamics.Events.Catalog, as: Cat, warn: false
      Search.run(Cat)
      """

      assert out(source) == """
             alias Orbital.Events.Search, as: Search
             alias Orbital.Events.Catalog, as: Cat, warn: false
             Search.run(Cat)
             """
    end

    test "multi-alias keeps a grouped form when the members still share a prefix" do
      source = "alias OrbitalDynamics.Events.{Catalog, Products.V1}\n"
      assert out(source) == "alias Orbital.Events.{Catalog, Products.V1}\n"
    end

    test "multi-alias of a renamed parent renames the group" do
      source = "alias OrbitalDynamics.{Events, Other}\n"

      assert out(source) == "alias Orbital.Events\nalias OrbitalDynamics.Other\n"
    end

    test "multi-alias is split when members diverge, with the indentation kept" do
      source = """
      defmodule M do
        alias OrbitalDynamics.{EventSearch, Events.Catalog, Study}
      end
      """

      assert out(source) == """
             defmodule M do
               alias Orbital.Events.Search, as: EventSearch
               alias Orbital.Events.Catalog
               alias OrbitalDynamics.Study
             end
             """
    end

    test "a multi-alias with nothing renamed is untouched" do
      source = "alias OrbitalDynamics.Other.{A, B.C}\n"
      assert out(source) == source
    end

    test "short references renamed differently from their alias become qualified" do
      source = """
      alias OrbitalDynamics.Study
      Study.run()
      Study.Manifest.load()
      """

      assert out(source) == """
             alias OrbitalDynamics.Study
             Study.run()
             Orbital.Studies.Manifest.load()
             """
    end

    test "references through a renamed alias head keep following it" do
      source = """
      alias OrbitalDynamics.Events
      Events.Catalog.fetch()
      """

      assert out(source) == """
             alias Orbital.Events
             Events.Catalog.fetch()
             """
    end

    test "a relative alias of an alias is resolved" do
      source = """
      alias OrbitalDynamics.Study
      alias Study.Manifest
      Manifest.load()
      """

      assert out(source) == """
             alias OrbitalDynamics.Study
             alias Orbital.Studies.Manifest
             Manifest.load()
             """
    end
  end

  describe "defmodule" do
    test "renames top-level modules and records the primary module" do
      result = rewrite("defmodule OrbitalDynamics.Events.Catalog do\n  def f, do: 1\nend\n")
      assert result.output =~ "defmodule Orbital.Events.Catalog do"
      assert result.primary == {"OrbitalDynamics.Events.Catalog", "Orbital.Events.Catalog"}
    end

    test "nested modules stay relative when their parent is renamed" do
      source = """
      defmodule OrbitalDynamics.Events do
        defmodule Inner do
          def f, do: Inner.g()
        end

        def run, do: Inner.f()
      end
      """

      result = rewrite(source)

      assert result.output == """
             defmodule Orbital.Events do
               defmodule Inner do
                 def f, do: Inner.g()
               end

               def run, do: Inner.f()
             end
             """

      assert result.warnings == []
      assert {"OrbitalDynamics.Events.Inner", "Orbital.Events.Inner"} in result.defs
    end

    test "a nested module mapped outside its parent is reported" do
      map = Engine.build_map([{"Outer.Inner", "Elsewhere.Inner"}])

      source = "defmodule Outer do\n  defmodule Inner do\n  end\nend\n"
      result = Engine.rewrite(source, :elixir, map)
      assert [warning] = result.warnings
      assert warning =~ "hoist"
    end
  end

  describe "other kinds" do
    test "text files get every module name rewritten" do
      result =
        rewrite("See `OrbitalDynamics.Events.Catalog` and OrbitalDynamics.EventsExtra.\n", :text)

      assert result.output == "See `Orbital.Events.Catalog` and OrbitalDynamics.EventsExtra.\n"
    end

    test "json is only listed" do
      source = ~s({"producer": "OrbitalDynamics.Events.Catalog"}\n)
      result = rewrite(source, :list_only)
      assert result.output == source
      assert [%{line: 1, kind: :embedded}] = result.strings
    end
  end

  test "a file without renamed names comes back byte for byte" do
    source = "defmodule Plain do\n  alias Other.Thing\n  def f, do: Thing.x()\nend\n"
    assert out(source) == source
  end
end
