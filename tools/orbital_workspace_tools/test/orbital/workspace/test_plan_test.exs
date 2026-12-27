defmodule Orbital.Workspace.TestPlanTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Orbital.Workspace.{Fixture, Packages, TestPlan}

  @graph [
    orbital_fixtures: [],
    orbital_foundation: [],
    orbital_planning: [:orbital_foundation],
    orbital_studies: [:orbital_planning],
    orbital_bench: [],
    orbital_dynamics: [:orbital_studies]
  ]

  defp workspace(root) do
    Fixture.packages!(root, @graph, Enum.map(@graph, fn {name, _} -> {name, deps: :any} end))

    Fixture.write!(root, [
      {"apps/orbital_workbench/mix.exs",
       Fixture.mix_exs(:orbital_workbench, [:orbital_foundation])},
      {"tools/orbital_workspace_tools/mix.exs", Fixture.mix_exs(:orbital_workspace_tools, [])},
      {"packages/orbital_fixtures/studies/a.json", "{}"},
      {"packages/orbital_fixtures/study_results/b.json", "{}"},
      {"packages/orbital_fixtures/lib/x.ex", ""}
    ])

    for {pkg, link} <- [
          {"orbital_bench", "studies"},
          {"orbital_studies", "studies"},
          {"orbital_studies", "study_results"}
        ] do
      File.ln_s!("../orbital_fixtures/#{link}", Path.join([root, "packages", pkg, link]))
    end

    # a symlink that does not point into the fixtures
    File.ln_s!("../orbital_foundation/lib", Path.join(root, "packages/orbital_planning/other"))

    {root, Packages.discover(root)}
  end

  defp names(%{entries: entries}), do: Enum.map(entries, & &1.name)

  defp pick(root, found, files, opts \\ []),
    do: TestPlan.select(root, found, {:files, files}, opts)

  test "detects the fixture links instead of listing them", %{tmp_dir: root} do
    workspace(root)

    assert TestPlan.fixture_links(root) == %{
             "studies" => [:orbital_bench, :orbital_studies],
             "study_results" => [:orbital_studies]
           }
  end

  test "a package file selects the package and its dependents, dependencies first",
       %{tmp_dir: root} do
    {root, found} = workspace(root)
    selection = pick(root, found, ["packages/orbital_planning/lib/a.ex"])

    assert names(selection) == [
             :orbital_planning,
             :orbital_studies,
             :orbital_dynamics
           ]

    [first, second, _] = selection.entries
    assert first.reasons == ["changed packages/orbital_planning/lib/a.ex"]
    assert second.reasons == ["depends on orbital_planning"]
  end

  test "--only-changed (dependents: false) selects only the changed package", %{tmp_dir: root} do
    {root, found} = workspace(root)

    assert names(pick(root, found, ["packages/orbital_planning/lib/a.ex"], dependents: false)) ==
             [:orbital_planning]
  end

  test "the app is a dependent only when it depends on a selected package", %{tmp_dir: root} do
    {root, found} = workspace(root)

    assert :orbital_workbench in names(
             pick(root, found, ["packages/orbital_foundation/lib/a.ex"])
           )

    refute :orbital_workbench in names(pick(root, found, ["packages/orbital_bench/lib/a.ex"]))

    refute :orbital_workbench in names(
             pick(root, found, ["packages/orbital_foundation/lib/a.ex"], dependents: false)
           )

    assert names(pick(root, found, ["apps/orbital_workbench/lib/a.ex"])) == [:orbital_workbench]
  end

  test "shared test support selects its readers and their dependents", %{tmp_dir: root} do
    {root, found} = workspace(root)
    file = "tools/test_support/check.exs"

    Fixture.write!(root, [
      {"packages/orbital_studies/test/test_helper.exs",
       ~s|Code.require_file("../../../#{file}", __DIR__)|},
      {"packages/orbital_bench/test/test_helper.exs",
       ~s|Code.require_file("../../../#{file}", __DIR__)|},
      {"packages/orbital_planning/test/test_helper.exs",
       ~s|Code.require_file("../../../tools/test_support/other.exs", __DIR__)|}
    ])

    assert names(pick(root, found, [file], dependents: false)) |> Enum.sort() == [
             :orbital_bench,
             :orbital_studies
           ]

    assert :orbital_dynamics in names(pick(root, found, [file]))
  end

  test "the shared Cargo helper selects its consumers from mix.exs", %{tmp_dir: root} do
    {root, found} = workspace(root)
    file = "tools/build_rust_nif"

    for package <- [:orbital_bench, :orbital_planning] do
      File.write!(
        Path.join(found[package].dir, "mix.exs"),
        ~s|Path.expand("../../#{file}", __DIR__)|,
        [:append]
      )
    end

    assert Enum.sort(names(pick(root, found, [file], dependents: false))) == [
             :orbital_bench,
             :orbital_planning
           ]

    assert :orbital_studies in names(pick(root, found, [file]))
  end

  test "tools files select only the tools project", %{tmp_dir: root} do
    {root, found} = workspace(root)

    assert names(pick(root, found, ["tools/orbital_workspace_tools/lib/a.ex"])) ==
             [:orbital_workspace_tools]
  end

  test "fixture files select the linking packages, the fixtures and their dependents",
       %{tmp_dir: root} do
    {root, found} = workspace(root)
    selection = pick(root, found, ["packages/orbital_fixtures/study_results/b.json"])

    assert names(selection) == [:orbital_fixtures, :orbital_studies, :orbital_dynamics]

    assert hd(tl(selection.entries)).reasons ==
             ["fixture packages/orbital_fixtures/study_results/b.json (linked as study_results/)"]

    assert :orbital_bench in names(
             pick(root, found, ["packages/orbital_fixtures/studies/a.json"])
           )

    # a fixture directory nothing links to is just a fixtures change
    assert names(pick(root, found, ["packages/orbital_fixtures/lib/x.ex"])) ==
             [:orbital_fixtures]
  end

  test "workspace-wide files select everything", %{tmp_dir: root} do
    {root, found} = workspace(root)

    for file <- TestPlan.workspace_files() do
      selection = pick(root, found, [file])
      assert length(selection.entries) == 8, file
      assert hd(selection.entries).reasons == ["workspace-wide file #{file}"]
    end
  end

  test "markdown selects nothing unless a test reads it", %{tmp_dir: root} do
    {root, found} = workspace(root)

    selection = pick(root, found, ["README.md", "packages/orbital_planning/README.md"])
    assert selection.entries == []
    assert {"README.md", "documentation"} in selection.ignored

    # the orbital_dynamics docs are read by a test (dynamics has no dependents here)
    assert names(pick(root, found, ["packages/orbital_dynamics/README.md"])) ==
             [:orbital_dynamics]

    assert names(pick(root, found, ["docs/feature_set/a.md"])) ==
             [:orbital_dynamics]
  end

  test "files outside every project select nothing, deleted packages are ignored",
       %{tmp_dir: root} do
    {root, found} = workspace(root)

    selection =
      pick(root, found, [
        "notes/PLAN.txt",
        "tools/oracle/x.ex",
        "packages/orbital_gone/lib/a.ex"
      ])

    assert selection.entries == []
    assert length(selection.ignored) == 3
  end

  test "names and --all", %{tmp_dir: root} do
    {root, found} = workspace(root)

    selection = TestPlan.select(root, found, {:names, ["planning"]})
    assert names(selection) == [:orbital_planning, :orbital_studies, :orbital_dynamics]

    assert names(TestPlan.select(root, found, {:names, ["tools", "workbench"]})) ==
             [:orbital_workbench, :orbital_workspace_tools]

    assert_raise Mix.Error, ~r/unknown package "nope"/, fn ->
      TestPlan.select(root, found, {:names, ["nope"]})
    end

    assert length(TestPlan.select(root, found, :all).entries) == 8
  end

  test "describe merges dependency reasons and truncates" do
    assert TestPlan.describe(["depends on a", "depends on b"]) == "depends on a, b"

    assert TestPlan.describe(["changed x", "changed y", "changed z"]) ==
             "changed x; changed y (+1 more)"
  end

  describe "changed_files/2" do
    defp git(root, args), do: {_, 0} = System.cmd("git", args, cd: root, stderr_to_stdout: true)

    test "covers committed, staged, unstaged and untracked files", %{tmp_dir: root} do
      git(root, ["init", "-q", "-b", "main"])
      git(root, ["config", "user.email", "t@example.com"])
      git(root, ["config", "user.name", "t"])

      Fixture.write!(root, [
        {"packages/a/lib/a.ex", "1"},
        {"packages/b/lib/b.ex", "1"},
        {"packages/c/lib/c.ex", "1"},
        {"packages/d/lib/d.ex", "1"}
      ])

      git(root, ["add", "."])
      git(root, ["commit", "-q", "-m", "base"])
      git(root, ["checkout", "-q", "-b", "topic"])

      Fixture.write!(root, [{"packages/a/lib/a.ex", "2"}])
      git(root, ["commit", "-qam", "committed"])

      # a change on main after the branch point is not part of the topic's change
      git(root, ["checkout", "-q", "main"])
      Fixture.write!(root, [{"packages/d/lib/d.ex", "2"}])
      git(root, ["commit", "-qam", "main moves"])
      git(root, ["checkout", "-q", "topic"])

      Fixture.write!(root, [{"packages/b/lib/b.ex", "2"}])
      git(root, ["add", "packages/b/lib/b.ex"])
      Fixture.write!(root, [{"packages/c/lib/c.ex", "2"}, {"packages/e/lib/e.ex", "new"}])

      changes = TestPlan.changed_files(root, "main")

      assert changes.files == [
               "packages/a/lib/a.ex",
               "packages/b/lib/b.ex",
               "packages/c/lib/c.ex",
               "packages/e/lib/e.ex"
             ]

      assert changes.base == "main"
    end

    test "raises on an unknown base", %{tmp_dir: root} do
      git(root, ["init", "-q", "-b", "main"])
      assert_raise Mix.Error, fn -> TestPlan.changed_files(root, "nowhere") end
    end
  end
end
