defmodule Orbital.Workspace.CargoTest do
  use ExUnit.Case, async: true

  alias Orbital.Workspace.{Gate, Packages, Repo, TestPlan}

  # Keep metadata subprocesses off the test selection path. --no-deps reports even
  # inactive, build and development path edges without fetching registry packages.
  defp metadata(root, manifest) do
    args =
      ~w(metadata --format-version 1 --locked --offline --no-deps --manifest-path) ++ [manifest]

    {output, status} = System.cmd("cargo", args, cd: root, stderr_to_stdout: true)

    assert status == 0,
           "cargo metadata failed for #{manifest}. Check workspace exclusions.\n#{output}"

    JSON.decode!(output)
  end

  defp member_owner!(dir, name, projects) do
    owner = Map.fetch!(TestPlan.cargo_members(), dir)
    assert Map.has_key?(projects, owner)
    assert String.starts_with?(name, "#{owner}_"), "Incorrect owner for #{name}"

    case Path.split(dir) do
      ["crates", ^name] ->
        :ok

      ["packages", package, "native", harness] ->
        assert package == Atom.to_string(owner) and name == "#{package}_#{harness}"

      _ ->
        flunk("Unexpected portable crate directory: #{dir}")
    end

    owner
  end

  defp check_edge!(projects, registry, from, to) do
    assert from in Gate.select(projects, [to]), "Mix will miss #{from} when #{to} changes"
    assert to in Packages.allowed(registry, from), "packages.exs forbids #{from} -> #{to}"
  end

  defp check_members!(members) do
    assert members == TestPlan.cargo_members(),
           "Unreviewed or missing Cargo member: #{inspect(members)}"
  end

  defp check_library!(dir, package) do
    refute package["name"] == "rustler", "Rustler is not portable"
    targets = package["targets"]

    for target <- targets do
      refute Enum.any?(target["kind"], &(&1 in ["custom-build", "proc-macro"])),
             "Unsupported target in #{dir}: #{inspect(target["kind"])}"
    end

    assert [lib] = Enum.filter(targets, &(&1["kind"] == ["lib"]))
    assert lib["src_path"] == Path.join(dir, "src/lib.rs")

    assert File.read!(lib["src_path"]) =~ ~r|\A(?://![^\n]*\n)*#!\[no_std\]$|m,
           "Expected unconditional no_std in #{dir}"
  end

  defp check_edges!(members, dependencies, reviewed) do
    edges =
      for {from, to, dep} <- dependencies,
          Map.has_key?(members, from) or Map.has_key?(members, to),
          uniq: true,
          do: {from, to, dep["kind"]}

    graph = :digraph.new([:acyclic])

    try do
      for {from, to, _} <- edges do
        :digraph.add_vertex(graph, from)
        :digraph.add_vertex(graph, to)

        refute match?({:error, _}, :digraph.add_edge(graph, from, to)),
               "Cargo cycle through #{from} -> #{to}"
      end
    after
      :digraph.delete(graph)
    end

    for {from, to, dep} <- dependencies, Map.has_key?(members, from) do
      refute dep["name"] == "rustler", "Rustler is not portable"

      assert is_nil(dep["source"]) and Map.has_key?(members, to),
             "Expected portable member path: #{inspect(dep)}"

      assert dep["kind"] in [nil, "dev"] and is_nil(dep["target"]) and dep["optional"] == false and
               dep["features"] == [],
             "Expected unconditional dependency without features: #{inspect(dep)}"
    end

    assert edges -- reviewed == [], "Unreviewed edges: #{inspect(edges -- reviewed)}"
    assert reviewed -- edges == [], "Stale edges: #{inspect(reviewed -- edges)}"
  end

  defp check_targets!(targets) do
    assert Enum.uniq(targets) == targets, "Duplicate Mix Cargo target in #{inspect(targets)}"
  end

  test "all Cargo roots, path edges and Mix clean targets agree with the workspace" do
    root = Repo.root!()
    projects = Packages.discover(root)
    registry = Packages.load_registry(root)

    {files, 0} =
      System.cmd("git", ~w(ls-files -z --cached --others --exclude-standard -- */Cargo.toml),
        cd: root
      )

    manifests = String.split(files, <<0>>, trim: true)
    workspace = metadata(root, "Cargo.toml")

    members =
      Map.new(workspace["packages"], fn package ->
        dir = package["manifest_path"] |> Path.dirname() |> Path.relative_to(root)
        {dir, member_owner!(dir, package["name"], projects)}
      end)

    check_members!(members)

    for {input, consumers} <- TestPlan.cargo_inputs() do
      assert File.exists?(Path.join(root, input)), "Missing portable input #{input}"
      assert consumers != [] and Enum.all?(consumers, &Map.has_key?(members, &1))
    end

    for "crates/" <> _ = manifest <- manifests do
      assert Map.has_key?(members, Path.dirname(manifest)), "Unregistered crate #{manifest}"
    end

    for package <- workspace["packages"] do
      check_library!(Path.dirname(package["manifest_path"]), package)
    end

    dependencies =
      Enum.flat_map(manifests, fn manifest ->
        dir = Path.dirname(manifest)
        info = if Map.has_key?(members, dir), do: workspace, else: metadata(root, manifest)
        expected = if Map.has_key?(members, dir), do: root, else: Path.join(root, dir)
        assert info["workspace_root"] == expected
        assert File.regular?(Path.join(expected, "Cargo.lock"))
        package = Enum.find(info["packages"], &(&1["manifest_path"] == Path.join(root, manifest)))

        for dep <- package["dependencies"] do
          to = if path = dep["path"], do: Path.relative_to(path, root)
          {dir, to, dep}
        end
      end)

    check_edges!(members, dependencies, TestPlan.cargo_edges())

    for {dir, dep, _} <- dependencies, dep != nil do
      assert Path.join(dep, "Cargo.toml") in manifests
      from = TestPlan.cargo_owner(dir)
      to = TestPlan.cargo_owner(dep)
      if from != to, do: check_edge!(projects, registry, from, to)
    end

    targets =
      for {name, project} <- projects,
          mix = File.read!(Path.join(project.dir, "mix.exs")),
          String.contains?(mix, "tools/build_rust_nif") do
        assert [_, target] = Regex.run(~r/Path\.join\(\[root, "cargo", "([^"]+)"\]\)/, mix),
               "Check Cargo output ownership for #{name}"

        assert "packages/#{name}/native/#{target}/Cargo.toml" in manifests
        target
      end

    check_targets!(targets)
  end

  @tag :tmp_dir
  test "an unlisted nested crate fails discovery", %{tmp_dir: root} do
    File.mkdir_p!(Path.join(root, "leaf/src"))
    File.write!(Path.join(root, "Cargo.toml"), "[workspace]\nresolver = \"3\"\n")

    File.write!(
      Path.join(root, "leaf/Cargo.toml"),
      "[package]\nname = \"leaf\"\nversion = \"0.1.0\"\n"
    )

    File.touch!(Path.join(root, "leaf/src/lib.rs"))

    assert_raise ExUnit.AssertionError, ~r/workspace exclusions/, fn ->
      metadata(root, "leaf/Cargo.toml")
    end
  end

  test "a path edge requires both Mix reachability and registry permission" do
    registry = Packages.parse_registry(a: [deps: []], b: [deps: []])
    projects = %{a: %{kind: :package, edges: []}, b: %{kind: :package, edges: []}}

    assert_raise ExUnit.AssertionError, ~r/Mix will miss/, fn ->
      check_edge!(projects, registry, :a, :b)
    end

    assert_raise ExUnit.AssertionError, ~r/packages.exs forbids/, fn ->
      check_edge!(put_in(projects.a.edges, [%{to: :b}]), registry, :a, :b)
    end
  end

  test "shared target names and unreviewed members fail the audit" do
    assert_raise ExUnit.AssertionError, ~r/Duplicate Mix/, fn -> check_targets!(~w(nif nif)) end

    assert_raise ExUnit.AssertionError, ~r/Unreviewed or missing/, fn ->
      check_members!(Map.put(TestPlan.cargo_members(), "extra", :extra))
    end
  end

  @tag :tmp_dir
  test "portable libraries require unconditional no_std and no build or proc macro target", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "src/lib.rs")
    File.mkdir_p!(Path.dirname(path))
    lib = %{"kind" => ["lib"], "src_path" => path}

    for source <- ["", "#![cfg_attr(not(test), no_std)]", "/*\n#![no_std]\n*/"] do
      File.write!(path, source)

      assert_raise ExUnit.AssertionError, ~r/unconditional no_std/, fn ->
        check_library!(dir, %{"targets" => [lib]})
      end
    end

    File.write!(path, "#![no_std]")

    for kind <- ["proc-macro", "custom-build"] do
      assert_raise ExUnit.AssertionError, ~r/Unsupported target/, fn ->
        check_library!(dir, %{"targets" => [lib, %{"kind" => [kind]}]})
      end
    end
  end

  @members %{"a" => :a, "b" => :b}
  @normal %{"name" => "b", "optional" => false, "features" => []}
  @edges [{"a", "b", nil}]

  test "portable dependencies reject external sources, nonmembers and Rustler" do
    for source <- ["registry+example", "git+example", nil] do
      assert_raise ExUnit.AssertionError, ~r/portable member path/, fn ->
        check_edges!(@members, [{"a", "outside", Map.put(@normal, "source", source)}], @edges)
      end
    end

    assert_raise ExUnit.AssertionError, ~r/Rustler/, fn ->
      check_edges!(@members, [{"a", "b", %{@normal | "name" => "rustler"}}], @edges)
    end
  end

  test "review distinguishes development and runtime edges" do
    dev = [{"a", "b", Map.put(@normal, "kind", "dev")}]
    approved = [{"a", "b", "dev"}]
    check_edges!(@members, dev, approved)

    assert_raise ExUnit.AssertionError, ~r/Unreviewed edges/, fn ->
      check_edges!(@members, dev, @edges)
    end

    assert_raise ExUnit.AssertionError, ~r/Unreviewed edges/, fn ->
      check_edges!(@members, [{"a", "b", @normal}], approved)
    end
  end

  test "approval covers only unconditional path edges" do
    for {key, value} <- [
          {"kind", "build"},
          {"optional", true},
          {"target", "cfg(unix)"},
          {"features", ["std"]}
        ] do
      assert_raise ExUnit.AssertionError, ~r/unconditional/, fn ->
        check_edges!(@members, [{"a", "b", Map.put(@normal, key, value)}], @edges)
      end
    end
  end

  test "review must match exactly and even development cycles fail" do
    edge = {"a", "b", @normal}

    assert_raise ExUnit.AssertionError, ~r/Cargo cycle/, fn ->
      check_edges!(@members, [edge, {"b", "a", Map.put(@normal, "kind", "dev")}], @edges)
    end

    assert_raise ExUnit.AssertionError, ~r/Unreviewed edges/, fn ->
      check_edges!(@members, [edge], [])
    end

    assert_raise ExUnit.AssertionError, ~r/Stale edges/, fn ->
      check_edges!(@members, [], @edges)
    end
  end

  test "selection follows a dependent member into an excluded adapter" do
    control = "crates/orbital_attitude_control"
    tag = "crates/orbital_foundation_estimate_tag"
    edges = [{control, tag, nil}, {"packages/orbital_bench/native/example", control, nil}]
    assert :orbital_bench in TestPlan.cargo_owners([tag], edges)
  end

  test "direct selection keeps adapters, harnesses and downstream examples scoped" do
    root = Repo.root!()
    projects = Packages.discover(root)

    direct = fn file ->
      TestPlan.select(root, projects, {:files, [file]}, dependents: false).entries
      |> Enum.map(& &1.name)
      |> Enum.sort()
    end

    for dir <- ["dynamics", "control_target"] do
      assert direct.("packages/orbital_attitude/native/#{dir}/src/lib.rs") == [:orbital_attitude]
    end

    assert direct.("packages/orbital_astro/native/j2/src/lib.rs") == [:orbital_astro]
    assert direct.("crates/README.md") == []
    assert direct.("crates/unlisted/Cargo.toml") == [:cargo, :orbital_workspace_tools]

    for file <- [
          "examples/attitude_control_consumer/src/main.rs",
          "tools/test_rust",
          "tools/check_control_consumer"
        ] do
      assert direct.(file) == [:cargo]
    end

    assert direct.("packages/orbital_estimation/test/fixtures/full_force_pv.csv") ==
             [:cargo, :orbital_bench, :orbital_estimation]

    assert direct.("crates/orbital_attitude_control/src/config.rs") ==
             [:cargo, :orbital_attitude, :orbital_bench]
  end

  test "portable sources, external inputs, manifests and shared dependencies select their consumers" do
    root = Repo.root!()
    projects = Packages.discover(root)

    select = fn source ->
      TestPlan.select(root, projects, source).entries |> Enum.map(& &1.name)
    end

    replay = "packages/orbital_bench/native/observation"

    for path <- ["src/main.rs", "fixtures/input.bin"] do
      names = select.({:files, [Path.join(replay, path)]})
      assert [:cargo, :orbital_bench, :orbital_dynamics] -- names == []
      refute :orbital_attitude in names
    end

    for {from, to, _} <- TestPlan.cargo_edges(), from == replay do
      assert :orbital_bench in TestPlan.cargo_owners([to])
    end

    tag = "crates/orbital_foundation_estimate_tag/src/lib.rs"
    names = select.({:files, [tag]})

    assert [
             :cargo,
             :orbital_workspace_tools,
             :orbital_resources,
             :orbital_contacts,
             :orbital_estimation,
             :orbital_estimation_study
           ] -- names == []

    refute :orbital_foundation in names
    refute :orbital_astro in names
    assert :cargo in select.({:names, ["foundation"]})

    for source <- [
          :all,
          {:names, ["attitude"]},
          {:files, ["crates/orbital_attitude_wheel_plant/src/plant.rs"]},
          {:files, ["crates/orbital_attitude_control/src/lib.rs"]},
          {:files, ["packages/orbital_attitude/test/fixtures/dynamics_baseline/tie.json"]}
        ] do
      names = select.(source)
      assert :orbital_bench in names
      assert :cargo in names and :orbital_attitude in names
    end

    for source <- [
          {:names, ["estimation"]},
          {:files, ["crates/orbital_estimation_navigation/src/lib.rs"]},
          {:files, ["crates/orbital_estimation_navigation/dev/j2.csv"]},
          {:files, ["packages/orbital_estimation/test/fixtures/full_force_pv.csv"]},
          {:files,
           [
             "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/reference.csv"
           ]}
        ] do
      names = select.(source)
      assert :orbital_bench in names
      assert :cargo in names and :orbital_estimation in names
    end

    for source <- [
          {:names, ["resources"]},
          {:files, ["crates/orbital_resources_shadow_observation/src/lib.rs"]},
          {:files, ["packages/orbital_resources/test/fixtures/shadow_observation/replay.bin"]}
        ] do
      names = select.(source)
      assert :orbital_bench in names
      assert :cargo in names and :orbital_resources in names
    end

    reference =
      "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/reference.csv"

    assert :orbital_evidence in select.({:files, [reference]})

    for file <- ["Cargo.toml", "Cargo.lock"] do
      names = select.({:files, [file]})

      assert [
               :cargo,
               :orbital_resources,
               :orbital_estimation,
               :orbital_attitude,
               :orbital_workspace_tools,
               :orbital_contacts
             ] -- names ==
               []

      refute :orbital_astro in names
    end

    consumers = [
      :orbital_attitude,
      :orbital_coverage,
      :orbital_mission_analysis,
      :orbital_reflector
    ]

    assert consumers -- select.({:files, ["packages/orbital_astro/native/trajectory/src/lib.rs"]}) ==
             []

    direct =
      TestPlan.select(root, projects, {:files, ["tools/build_rust_nif"]}, dependents: false)

    assert consumers -- Enum.map(direct.entries, & &1.name) == []
    refute :cargo in select.({:files, ["packages/orbital_sgp4/lib/example.ex"]})
  end
end
