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

  defp owner(dir) do
    ["packages", package | _] = Path.split(dir)
    String.to_existing_atom(package)
  end

  defp check_edge!(projects, registry, from, to) do
    assert from in Gate.select(projects, [to]), "Mix will miss #{from} when #{to} changes"
    assert to in Packages.allowed(registry, from), "packages.exs forbids #{from} -> #{to}"
  end

  defp check_portable!(package) do
    assert package["dependencies"] == [],
           "Unapproved portable dependencies: #{inspect(package["dependencies"])}"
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
        check_portable!(package)
        {dir, owner(dir)}
      end)

    assert members == TestPlan.cargo_members()

    for manifest <- manifests do
      dir = Path.dirname(manifest)
      info = metadata(root, manifest)
      expected = if Map.has_key?(members, dir), do: root, else: Path.join(root, dir)
      assert info["workspace_root"] == expected
      assert File.regular?(Path.join(expected, "Cargo.lock"))
      package = Enum.find(info["packages"], &(&1["manifest_path"] == Path.join(root, manifest)))

      for %{"path" => path} <- package["dependencies"] do
        dep = Path.relative_to(path, root)
        assert Path.join(dep, "Cargo.toml") in manifests
        if owner(dir) != owner(dep), do: check_edge!(projects, registry, owner(dir), owner(dep))
      end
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

  test "shared target names and Rustler in portable dependencies fail the audit" do
    assert_raise ExUnit.AssertionError, ~r/Duplicate Mix/, fn -> check_targets!(~w(nif nif)) end

    assert_raise ExUnit.AssertionError, ~r/rustler/, fn ->
      check_portable!(%{"dependencies" => [%{"name" => "rustler"}]})
    end
  end

  test "portable sources, external inputs, manifests and shared dependencies select their consumers" do
    root = Repo.root!()
    projects = Packages.discover(root)

    select = fn source ->
      TestPlan.select(root, projects, source).entries |> Enum.map(& &1.name)
    end

    for source <- [
          :all,
          {:names, ["attitude"]},
          {:files, ["packages/orbital_attitude/native/control/src/lib.rs"]},
          {:files, ["packages/orbital_attitude/test/fixtures/dynamics_baseline/tie.json"]}
        ] do
      names = select.(source)
      assert :cargo in names and :orbital_attitude in names
    end

    for source <- [
          {:names, ["estimation"]},
          {:files, ["packages/orbital_estimation/native/navigation/src/lib.rs"]},
          {:files, ["packages/orbital_estimation/native/navigation/dev/j2.csv"]},
          {:files, ["packages/orbital_estimation/test/fixtures/full_force_pv.csv"]},
          {:files,
           [
             "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/reference.csv"
           ]}
        ] do
      names = select.(source)
      assert :cargo in names and :orbital_estimation in names
    end

    for source <- [
          {:names, ["resources"]},
          {:files, ["packages/orbital_resources/native/shadow_observation/src/lib.rs"]},
          {:files, ["packages/orbital_resources/test/fixtures/shadow_observation/replay.bin"]}
        ] do
      names = select.(source)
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
