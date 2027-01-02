defmodule Orbital.Workspace.CargoTest do
  use ExUnit.Case, async: true

  alias Orbital.Workspace.{CargoInventory, Gate, Packages, Repo, TestPlan}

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

  # Naming exemptions only. Remove each exemption when its package moves.
  @legacy ~w(
    orbital_astro_ephemeris
    orbital_astro_forces
    orbital_astro_gravity
    orbital_astro_numerical
    orbital_astro_surface_forces
    orbital_attitude_agility
    orbital_attitude_articulation
    orbital_attitude_control
    orbital_attitude_envelope
    orbital_attitude_phase
    orbital_attitude_simulation
    orbital_attitude_slew
    orbital_attitude_test_support
    orbital_attitude_vehicle
    orbital_attitude_wheel_plant
    orbital_campaign_feasibility
    orbital_campaign_strategy
    orbital_contacts_capacity
    orbital_contacts_contention
    orbital_contacts_network
    orbital_data_storage_ledger
    orbital_data_storage_recorder
    orbital_estimation_filter
    orbital_estimation_fit
    orbital_estimation_measurement
    orbital_estimation_navigation
    orbital_events_access
    orbital_foundation_estimate_tag
    orbital_foundation_rotation
    orbital_j2
    orbital_link_pass
    orbital_maneuver_design_budget
    orbital_maneuver_design_targeting
    orbital_mission_analysis_articulated
    orbital_mission_analysis_battery_circuit
    orbital_mission_analysis_electrothermal
    orbital_mission_analysis_hold
    orbital_mission_analysis_mesh
    orbital_mission_analysis_power_balance
    orbital_mission_analysis_power_loop
    orbital_mission_analysis_scheduling
    orbital_mission_analysis_solar
    orbital_mission_analysis_thermal
    orbital_mission_analysis_timeline
    orbital_optimization_ranking
    orbital_optimization_search
    orbital_orientation
    orbital_propulsion_system
    orbital_reflector_illumination
    orbital_replanning_repair
    orbital_resources_energy
    orbital_resources_projection
    orbital_resources_shadow_observation
    orbital_sgp4_ephemeris
    orbital_sgp4_model
    orbital_trajectory
  )
  @astro_names ~w(orbital_orientation orbital_j2 orbital_trajectory)
  @reserved ~w(
    orbital core alloc std proc_macro test
    as break const continue crate else enum extern false fn for if impl in let loop
    match mod move mut pub ref return self static struct super trait true type unsafe
    use where while async await dyn abstract become box do final gen macro override
    priv try typeof unsized virtual yield
  )

  defp import_name(name), do: String.replace(name, "-", "_")

  defp check_names!(packages) do
    for {name, entries} <- Enum.group_by(packages, &String.downcase(import_name(&1["name"]))) do
      assert length(entries) == 1,
             "Ambiguous Cargo name #{name}: #{inspect(Enum.map(entries, & &1["manifest_path"]))}"
    end
  end

  defp check_exemptions!(inventory) do
    for name <- @legacy do
      assert Map.has_key?(inventory, "crates/" <> name), "Stale Cargo exemption #{name}"
    end
  end

  defp check_family!(family) do
    assert family =~ ~r/\A[a-z][a-z0-9]*\z/ and family not in @reserved,
           "Invalid Cargo family #{family}"
  end

  defp member_owner!(dir, package, member, owners, inventory) do
    %{class: class, owner: owner, floor: floor} = member
    name = package["name"]
    assert owner in owners, "Unknown Cargo owner #{owner}"
    assert package["rust_version"] == floor, "Rust floor mismatch for #{name}"

    case {class, Path.split(dir)} do
      {kind, ["crates", ^name]} when kind in ["portable", "host", "support"] ->
        cond do
          name in @astro_names ->
            assert owner == :orbital_astro and kind == "host",
                   "Incorrect owner or class for #{name}"

          name in @legacy ->
            prefixes = Enum.filter(owners, &String.starts_with?(name, "#{&1}_"))

            assert owner == Enum.max_by(prefixes, &byte_size(Atom.to_string(&1)), fn -> nil end),
                   "Incorrect owner for #{name}"

          true ->
            check_family!(name)
        end

      {kind, ["crates", family, ^name]} when kind in ["portable", "host", "support"] ->
        check_family!(family)
        assert Map.has_key?(inventory, "crates/" <> family), "Missing primary for #{name}"

        assert name =~ ~r/\A#{family}(-[a-z][a-z0-9]*)+\z/ and import_name(name) not in @reserved,
               "Invalid companion #{name}"

      {"harness", ["packages", package, "native", harness]} ->
        assert package == Atom.to_string(owner) and name == "#{package}_#{harness}",
               "Incorrect harness owner or name for #{name}"

      _ ->
        flunk("Unexpected Cargo layout for #{name}: #{dir}")
    end

    owner
  end

  defp check_input!(root, input, consumers, members) do
    assert File.exists?(Path.join(root, input)), "Missing Cargo input #{input}"

    assert consumers != [] and Enum.all?(consumers, &Map.has_key?(members, &1)),
           "Stale readers for #{input}"
  end

  defp check_thumb!(actual, expected) do
    assert Enum.sort(actual) == Enum.sort(expected), "Thumb library selection mismatch"
  end

  defp check_edge!(projects, registry, from, to) do
    assert from in Gate.select(projects, [to]), "Mix will miss #{from} when #{to} changes"
    assert to in Packages.allowed(registry, from), "packages.exs forbids #{from} -> #{to}"
  end

  defp check_members!(members) do
    assert members == TestPlan.cargo_members(),
           "Unreviewed or missing Cargo member: #{inspect(members)}"
  end

  defp check_library!(dir, package, class \\ "portable") do
    refute package["name"] == "rustler", "Rustler is excluded from the workspace"
    targets = package["targets"]

    for target <- targets do
      refute Enum.any?(target["kind"], &(&1 in ["custom-build", "proc-macro"])),
             "Unsupported target in #{dir}: #{inspect(target["kind"])}"
    end

    assert [lib] = Enum.filter(targets, &(&1["kind"] == ["lib"]))
    assert lib["name"] == import_name(package["name"]), "Unexpected library name in #{dir}"
    assert lib["src_path"] == Path.join(dir, "src/lib.rs")

    if class != "host" do
      assert File.read!(lib["src_path"]) =~ ~r|\A(?://![^\n]*\n)*#!\[no_std\]$|m,
             "Expected unconditional no_std in #{dir}"
    end

    :ok
  end

  defp check_edges!(members, dependencies, reviewed) do
    edges =
      for {from, to, dep} <- dependencies,
          to != nil,
          uniq: true,
          do: {from, to, dep["kind"]}

    for {from, to, kind} <- edges do
      refute members[from] == "support", "Test support must be independent"

      if members[to] == "support" do
        assert (members[from] in ["portable", "host"] and kind == "dev") or
                 (from == "packages/orbital_attitude/native/control_target" and kind == "build"),
               "Forbidden test support dependency from #{from}"
      end

      refute members[to] == "harness", "Dependency on harness from #{from}"

      if members[from] in ["portable", "harness"] do
        refute members[to] == "host", "Host dependency from #{from} to #{to}"
      end
    end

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
      refute dep["name"] == "rustler", "Rustler is excluded from the workspace"

      assert is_nil(dep["source"]) and Map.has_key?(members, to),
             "Expected workspace member path: #{inspect(dep)}"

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

    inventory = TestPlan.cargo_inventory()
    check_exemptions!(inventory)
    owners = Map.keys(Map.take(projects, Map.keys(registry)))

    members =
      Map.new(workspace["packages"], fn package ->
        dir = package["manifest_path"] |> Path.dirname() |> Path.relative_to(root)
        member = Map.fetch!(inventory, dir)
        check_library!(Path.dirname(package["manifest_path"]), package, member.class)
        {dir, member_owner!(dir, package, member, owners, inventory)}
      end)

    check_members!(members)

    for {input, consumers} <- TestPlan.cargo_inputs() do
      check_input!(root, input, consumers, members)
    end

    for "crates/" <> _ = manifest <- manifests do
      assert Map.has_key?(members, Path.dirname(manifest)), "Unregistered crate #{manifest}"
    end

    classes = Map.new(inventory, fn {dir, member} -> {dir, member.class} end)

    expected =
      for package <- workspace["packages"],
          path = Path.dirname(package["manifest_path"]),
          class = Map.fetch!(classes, Path.relative_to(path, root)),
          class in ["portable", "harness", "support"],
          do: package["name"]

    {listed, 0} = System.cmd(Path.join(root, "tools/check_portable_targets"), ["--list"])
    check_thumb!(String.split(listed), expected)

    packages =
      for manifest <- manifests do
        dir = Path.dirname(manifest)
        info = if Map.has_key?(members, dir), do: workspace, else: metadata(root, manifest)
        expected = if Map.has_key?(members, dir), do: root, else: Path.join(root, dir)
        assert info["workspace_root"] == expected
        assert File.regular?(Path.join(expected, "Cargo.lock"))
        package = Enum.find(info["packages"], &(&1["manifest_path"] == Path.join(root, manifest)))

        assert package, "Missing package for #{manifest}"
        package
      end

    check_names!(packages)

    dependencies =
      for package <- packages, dep <- package["dependencies"] do
        dir = package["manifest_path"] |> Path.dirname() |> Path.relative_to(root)
        to = if path = dep["path"], do: Path.relative_to(path, root)
        {dir, to, dep}
      end

    check_edges!(classes, dependencies, TestPlan.cargo_edges())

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
        paths = Regex.scan(~r/Path\.join\(\[root, "cargo", "([^"]+)"\]\)/, mix)
        assert paths != [], "Check Cargo output ownership for #{name}"

        for [_, target] <- paths do
          assert "packages/#{name}/native/#{target}/Cargo.toml" in manifests
          target
        end
      end

    check_targets!(List.flatten(targets))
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
    lib = %{"name" => "sample", "kind" => ["lib"], "src_path" => path}

    for class <- ["portable", "support"],
        source <- ["", "#![cfg_attr(not(test), no_std)]", "/*\n#![no_std]\n*/"] do
      File.write!(path, source)

      assert_raise ExUnit.AssertionError, ~r/unconditional no_std/, fn ->
        check_library!(dir, %{"name" => "sample", "targets" => [lib]}, class)
      end
    end

    File.write!(path, "#![no_std]")

    for kind <- ["proc-macro", "custom-build"] do
      assert_raise ExUnit.AssertionError, ~r/Unsupported target/, fn ->
        check_library!(dir, %{"name" => "sample", "targets" => [lib, %{"kind" => [kind]}]})
      end
    end
  end

  @members %{"a" => "portable", "b" => "portable"}
  @normal %{"name" => "b", "optional" => false, "features" => []}
  @edges [{"a", "b", nil}]

  test "inventory rejects malformed, duplicate and stale rows and missing target checks" do
    row = "portable orbital_a 1.91 crates/orbital_a_core"

    for bad <- [
          row <> "\n\n",
          "orbital_a 1.91 crates/x",
          "  orbital_a 1.91 crates/x",
          "other orbital_a 1.91 crates/x",
          row <> "\n" <> row
        ] do
      assert_raise ArgumentError, fn -> CargoInventory.parse!(bad) end
    end

    assert_raise ExUnit.AssertionError, ~r/missing Cargo member/, fn ->
      check_members!(Map.delete(TestPlan.cargo_members(), "crates/orbital_orientation"))
    end

    assert_raise ExUnit.AssertionError, ~r/Thumb library selection/, fn ->
      check_thumb!(["core"], ["core", "harness"])
    end

    assert_raise ExUnit.AssertionError, ~r/Missing Cargo input/, fn ->
      check_input!(Repo.root!(), "missing-input", ["a"], @members)
    end

    assert_raise ExUnit.AssertionError, ~r/Stale readers/, fn ->
      check_input!(Repo.root!(), "Cargo.toml", ["absent"], @members)
    end
  end

  test "classification binds the package name, layout, floor and registered owner" do
    owners = [:orbital_a, :orbital_astro, :orbital_attitude, :orbital, :orbital_foundation]
    package = %{"name" => "orbital_attitude_control", "rust_version" => "1.91"}
    member = %{class: "portable", owner: :orbital_attitude, floor: "1.91"}
    dir = "crates/orbital_attitude_control"

    for {path, spec, entry, reason} <- [
          {dir, package, %{member | owner: :orbital}, ~r/Incorrect owner/},
          {"packages/orbital_a/native/core", package, %{member | class: "harness"},
           ~r/harness owner/},
          {"crates/orbital_j2", %{package | "name" => "orbital_j2"},
           %{member | owner: :orbital_astro}, ~r/Incorrect owner or class/},
          {dir, package, %{member | class: "harness"}, ~r/layout/},
          {"packages/orbital_a/native/core", package, member, ~r/layout/},
          {"packages/orbital_a/native/core", package, %{member | class: "host"}, ~r/layout/},
          {"crates/other", package, member, ~r/layout/},
          {dir, package, %{member | owner: :orbital_astro}, ~r/Incorrect owner/},
          {dir, package, %{member | owner: :missing}, ~r/Unknown Cargo owner/},
          {dir, package, %{member | floor: "1.86"}, ~r/floor mismatch/},
          {"crates/orbital_j2", %{package | "name" => "orbital_j2"}, %{member | class: "host"},
           ~r/Incorrect owner/}
        ] do
      assert_raise ExUnit.AssertionError, reason, fn ->
        member_owner!(path, spec, entry, owners, %{})
      end
    end
  end

  test "family names and imports are unambiguous across workspace and excluded roots" do
    inventory =
      CargoInventory.parse!(
        "portable orbital_a 1.91 crates/fam\nhost orbital_b 1.91 crates/fam/fam-part"
      )

    owners = [:orbital_a, :orbital_b, :orbital_foundation]

    check = fn dir, name, row ->
      member_owner!(dir, %{"name" => name, "rust_version" => "1.91"}, row, owners, inventory)
    end

    primary = inventory["crates/fam"]
    assert check.("crates/fam", "fam", primary) == :orbital_a

    assert check.("crates/fam/fam-part", "fam-part", inventory["crates/fam/fam-part"]) ==
             :orbital_b

    for name <- ~w(orbital orbital_a_extra orbital-new fam_part core async 2fam Fam fam-part) do
      assert_raise ExUnit.AssertionError, ~r/Invalid Cargo family/, fn ->
        check.("crates/" <> name, name, primary)
      end
    end

    for {dir, name, reason} <- [
          {"crates/fam/fam-part/deep", "deep", ~r/layout/},
          {"crates/fam/part", "fam-part", ~r/layout/},
          {"crates/fam/part", "part", ~r/Invalid companion/},
          {"crates/fam/fam_part", "fam_part", ~r/Invalid companion/},
          {"crates/other/other-part", "other-part", ~r/Missing primary/}
        ] do
      assert_raise ExUnit.AssertionError, reason, fn -> check.(dir, name, primary) end
    end

    assert_raise ExUnit.AssertionError, ~r/Stale Cargo exemption/, fn ->
      check_exemptions!(inventory)
    end

    for {name, path} <- [{"fam_part", "crates/fam_part"}, {"Fam-Part", "packages/a/native/part"}] do
      assert_raise ExUnit.AssertionError, ~r/Ambiguous Cargo name/, fn ->
        check_names!([
          %{"name" => "fam-part", "manifest_path" => "crates/fam/fam-part/Cargo.toml"},
          %{"name" => name, "manifest_path" => path <> "/Cargo.toml"}
        ])
      end
    end

    lib = %{"kind" => ["lib"], "name" => "custom", "src_path" => "dir/src/lib.rs"}

    assert_raise ExUnit.AssertionError, ~r/Unexpected library name/, fn ->
      check_library!("dir", %{"name" => "fam-part", "targets" => [lib]}, "host")
    end
  end

  test "target restrictions apply even to reviewed paths and development dependencies" do
    classes = Map.merge(@members, %{"host" => "host", "bench" => "harness"})
    check_edges!(classes, [{"host", "a", @normal}], [{"host", "a", nil}])

    for kind <- [nil, "dev"], from <- ["a", "bench"] do
      assert_raise ExUnit.AssertionError, ~r/Host dependency/, fn ->
        check_edges!(classes, [{from, "host", Map.put(@normal, "kind", kind)}], [
          {from, "host", kind}
        ])
      end
    end

    assert_raise ExUnit.AssertionError, ~r/Host dependency/, fn ->
      check_edges!(
        classes,
        [{"a", "b", @normal}, {"b", "host", @normal}],
        @edges ++ [{"b", "host", nil}]
      )
    end

    assert_raise ExUnit.AssertionError, ~r/Dependency on harness/, fn ->
      check_edges!(classes, [{"host", "bench", @normal}], [{"host", "bench", nil}])
    end

    assert_raise ExUnit.AssertionError, ~r/Unreviewed edges/, fn ->
      check_edges!(classes, [{"adapter", "shared_adapter", @normal}], [])
    end
  end

  test "test support stays independent and outside runtime graphs" do
    classes = Map.put(@members, "fixtures", "support")
    target = "packages/orbital_attitude/native/control_target"

    for {from, to, kind} <- [
          {"a", "fixtures", nil},
          {"a", "fixtures", "build"},
          {target, "fixtures", nil},
          {"adapter", "fixtures", "build"},
          {"fixtures", "a", nil},
          {"fixtures", "a", "dev"}
        ] do
      assert_raise ExUnit.AssertionError, ~r/support/, fn ->
        check_edges!(classes, [{from, to, Map.put(@normal, "kind", kind)}], [{from, to, kind}])
      end
    end
  end

  test "portable dependencies reject external sources, nonmembers and Rustler" do
    for source <- ["registry+example", "git+example", nil] do
      assert_raise ExUnit.AssertionError, ~r/workspace member path/, fn ->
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

  test "rotation arithmetic has no dependencies and stays below attitude callers" do
    rotation = "crates/orbital_foundation_rotation"
    edges = TestPlan.cargo_edges()
    refute Enum.any?(edges, fn {from, _, _} -> from == rotation end)

    assert Enum.sort(for {from, ^rotation, kind} <- edges, do: {from, kind}) == [
             {"crates/ardatz", nil},
             {"crates/orbital_attitude_agility", nil},
             {"crates/orbital_attitude_articulation", nil},
             {"crates/orbital_attitude_control", nil},
             {"crates/orbital_attitude_envelope", nil},
             {"crates/orbital_attitude_simulation", nil},
             {"crates/orbital_attitude_slew", nil},
             {"crates/orbital_attitude_vehicle", nil},
             {"crates/orbital_attitude_wheel_plant", nil},
             {"crates/orbital_link_pass", nil},
             {"crates/orbital_propulsion_system", nil},
             {"packages/orbital_attitude/native/control_target", nil},
             {"packages/orbital_attitude/native/control_target", "build"},
             {"packages/orbital_attitude/native/dynamics", nil},
             {"packages/orbital_bench/native/observation", nil}
           ]
  end

  test "selection follows a dependent member into an excluded adapter" do
    control = "crates/orbital_attitude_control"
    tag = "crates/orbital_foundation_estimate_tag"
    edges = [{control, tag, nil}, {"packages/orbital_bench/native/example", control, nil}]
    assert :orbital_bench in TestPlan.cargo_owners([tag], edges)
  end

  @tag :tmp_dir
  test "the Mix cache hashes family manifests and independent Cargo roots", %{tmp_dir: tmp} do
    root = Repo.root!()

    key =
      File.stream!(Path.join(root, ".github/workflows/ci.yml"))
      |> Enum.find(&String.match?(&1, ~r/^\s*key: mix-/))

    patterns =
      for [_, args] <- Regex.scan(~r/hashFiles\(([^)]+)\)/, key),
          [_, pattern] <- Regex.scan(~r/'([^']+)'/, args) do
        assert pattern =~ ~r/\A[\w.\/*-]+\z/
        pattern
      end

    {files, 0} = System.cmd("git", ~w(ls-files -z -- */Cargo.toml), cd: root)

    manifests =
      ~w(crates/fam/Cargo.toml crates/fam/fam-part/Cargo.toml) ++
        String.split(files, <<0>>, trim: true)

    for manifest <- manifests do
      path = Path.join(tmp, manifest)
      File.mkdir_p!(Path.dirname(path))
      File.touch!(path)
    end

    matched =
      for pattern <- patterns,
          path <- Path.wildcard(Path.join(tmp, pattern)),
          do: Path.relative_to(path, tmp)

    assert manifests -- matched == []
  end

  test "family changes follow the nearest registered member and its consumers" do
    primary = "crates/fam"
    part = "crates/fam/fam-part"
    other = "crates/fam/fam-other"
    legacy = "crates/orbital_x"
    adapter = "packages/b/native/reader"

    cargo = %{
      members: %{primary => :a, part => :b, other => :a, legacy => :x},
      entry_points: [primary, legacy],
      edges: [{adapter, part, nil}],
      adapters: [],
      inputs: %{}
    }

    units = Map.from_keys([:a, :b, :x, :cargo, :orbital_workspace_tools], %{})

    selected = fn context, file ->
      assert {:units, names, _} = TestPlan.classify(file, units, %{}, context)
      names
    end

    assert selected.(cargo, primary <> "/src/module.rs") == [:a, :cargo]
    assert selected.(cargo, primary <> "/src/lib.rs") == [:a, :cargo, :orbital_workspace_tools]
    assert selected.(cargo, part <> "/src/module.rs") == [:b, :cargo]
    assert selected.(cargo, other <> "/src/module.rs") == [:cargo]
    assert selected.(cargo, legacy <> "/src/module.rs") == [:cargo, :x]

    for path <- ["/Cargo.toml", "/src/lib.rs"] do
      assert selected.(cargo, part <> path) == [:b, :cargo, :orbital_workspace_tools]
    end

    linked = %{cargo | edges: [{part, primary, nil} | cargo.edges]}
    assert selected.(linked, primary <> "/src/module.rs") == [:a, :b, :cargo]
    assert selected.(linked, part <> "/src/module.rs") == [:b, :cargo]

    removed = %{cargo | members: Map.delete(cargo.members, part), edges: []}

    for {context, dir} <- [
          {removed, part},
          {cargo, primary <> "/fam-new"},
          {cargo, part <> "/deep"}
        ] do
      assert {:units, [:cargo, :orbital_workspace_tools], "unregistered crate " <> _} =
               TestPlan.classify(dir <> "/Cargo.toml", units, %{}, context)
    end
  end

  test "direct selection keeps adapters, harnesses and downstream examples scoped" do
    root = Repo.root!()
    projects = Packages.discover(root)

    direct = fn file ->
      TestPlan.select(root, projects, {:files, [file]}, dependents: false).entries
      |> Enum.map(& &1.name)
      |> Enum.sort()
    end

    assert direct.("packages/orbital_contacts/native/contention/src/lib.rs") == [
             :orbital_contacts
           ]

    assert direct.("packages/orbital_campaign/native/feasibility/src/lib.rs") == [
             :orbital_campaign
           ]

    assert direct.("crates/orbital_campaign_feasibility/src/lib.rs") == [
             :cargo,
             :orbital_campaign,
             :orbital_workspace_tools
           ]

    assert direct.("packages/orbital_campaign/native/strategy/src/lib.rs") == [
             :orbital_campaign
           ]

    assert direct.("crates/orbital_campaign_strategy/src/lib.rs") == [
             :cargo,
             :orbital_campaign,
             :orbital_replanning,
             :orbital_workspace_tools
           ]

    assert direct.("packages/orbital_replanning/native/repair/src/lib.rs") == [
             :orbital_replanning
           ]

    assert direct.("crates/orbital_replanning_repair/src/lib.rs") == [
             :cargo,
             :orbital_replanning,
             :orbital_workspace_tools
           ]

    assert direct.("packages/orbital_optimization/native/ranking/src/lib.rs") == [
             :orbital_optimization
           ]

    assert direct.("crates/orbital_optimization_ranking/src/order.rs") == [
             :cargo,
             :orbital_optimization
           ]

    assert direct.("packages/orbital_optimization/native/search/src/lib.rs") == [
             :orbital_optimization
           ]

    assert direct.("crates/orbital_optimization_search/src/grid.rs") == [
             :cargo,
             :orbital_optimization
           ]

    assert direct.("packages/orbital_mission_analysis/native/solar/src/lib.rs") == [
             :orbital_mission_analysis
           ]

    assert direct.("crates/orbital_mission_analysis_solar/src/electrical.rs") == [
             :cargo,
             :orbital_mission_analysis
           ]

    assert direct.("packages/orbital_contacts/native/network/src/lib.rs") == [:orbital_contacts]

    assert direct.("packages/orbital_contacts/test/fixtures/network.txt") == [
             :cargo,
             :orbital_contacts
           ]

    assert direct.("packages/orbital_estimation/native/estimation/src/filter.rs") == [
             :orbital_estimation
           ]

    for path <- [
          "crates/orbital_estimation_fit/tests/iteration.rs",
          "packages/orbital_estimation/test/fixtures/fit_arc.txt",
          "crates/orbital_estimation_measurement/tests/physics.rs",
          "packages/orbital_estimation/test/fixtures/measurement_arc.txt"
        ] do
      assert direct.(path) == [:cargo, :orbital_estimation]
    end

    assert direct.("crates/orbital_estimation_filter/tests/update.rs") == [
             :cargo,
             :orbital_estimation
           ]

    assert direct.("packages/orbital_estimation/test/fixtures/filter_update.txt") == [
             :cargo,
             :orbital_estimation
           ]

    assert direct.("packages/orbital_contacts/native/capacity/src/lib.rs") == [:orbital_contacts]

    assert direct.("crates/orbital_contacts_capacity/tests/packing.rs") == [
             :cargo,
             :orbital_contacts
           ]

    assert direct.("packages/orbital_contacts/test/fixtures/capacity.txt") == [
             :cargo,
             :orbital_contacts
           ]

    assert direct.("packages/orbital_sgp4/native/sgp4/src/lib.rs") == [:orbital_sgp4]

    for notice <- ["LICENSE.python-sgp4", "LICENSE.sidereon"] do
      assert direct.("packages/orbital_sgp4/native/sgp4/#{notice}") == [:cargo, :orbital_sgp4]
    end

    # The dated wrapper has no Mix adapter. Its model still feeds the catalog.
    assert direct.("crates/orbital_sgp4_ephemeris/src/lib.rs") ==
             [:cargo, :orbital_workspace_tools]

    assert direct.("crates/orbital_sgp4_ephemeris/tests/contracts.rs") == [:cargo]
    assert direct.("crates/orbital_sgp4_model/src/vallado.rs") == [:cargo, :orbital_sgp4]

    assert direct.("crates/orbital_astro_surface_forces/tests/stages.csv") == [
             :cargo,
             :orbital_astro
           ]

    assert direct.("packages/orbital_astro/native/surface_forces/src/lib.rs") == [:orbital_astro]

    srp = "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_srp/spots.csv"
    assert direct.(srp) == [:cargo, :orbital_astro, :orbital_evidence]

    assert direct.("packages/orbital_astro/native/gravity_field/src/lib.rs") == [:orbital_astro]
    assert direct.("crates/orbital_astro_gravity/src/packed.rs") == [:cargo, :orbital_astro]

    assert direct.("packages/orbital_astro/test/fixtures/gravity/static.txt") == [
             :cargo,
             :orbital_astro
           ]

    for file <- ["spot.csv", "oracle.csv"] do
      path =
        "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/" <>
          file

      assert direct.(path) == [:cargo, :orbital_astro, :orbital_evidence]
    end

    assert {"crates/orbital_attitude_slew", "crates/orbital_attitude_control", "dev"} in TestPlan.cargo_edges()

    assert direct.("crates/orbital_attitude_slew/tests/reference.rs") == [
             :cargo,
             :orbital_attitude
           ]

    assert direct.("crates/orbital_attitude_slew/src/lib.rs") ==
             direct.("crates/orbital_attitude_agility/src/lib.rs")

    assert direct.("crates/orbital_attitude_envelope/src/lib.rs") ==
             direct.("crates/orbital_attitude_agility/src/lib.rs")

    assert direct.("crates/orbital_attitude_agility/src/lib.rs") == [
             :cargo,
             :orbital_attitude,
             :orbital_workspace_tools
           ]

    assert direct.("crates/orbital_attitude_simulation/src/step.rs") == [
             :cargo,
             :orbital_attitude
           ]

    assert direct.("crates/orbital_attitude_simulation/src/lib.rs") == [
             :cargo,
             :orbital_attitude,
             :orbital_workspace_tools
           ]

    for dir <- ["dynamics", "control_target"] do
      assert direct.("packages/orbital_attitude/native/#{dir}/src/lib.rs") == [:orbital_attitude]
    end

    for file <- ["lib.rs", "state.rs"] do
      assert direct.("packages/orbital_astro/native/earth_orientation/src/#{file}") ==
               [:orbital_astro]
    end

    assert direct.("crates/orbital_orientation/src/state.rs") ==
             direct.("crates/orbital_orientation/src/time.rs")

    assert direct.("packages/orbital_astro/native/orientation_wire/src/lib.rs") ==
             [:orbital_astro, :orbital_events, :orbital_mission_analysis, :orbital_reflector]

    assert direct.("packages/orbital_astro/native/trajectory_nif/src/lib.rs") ==
             [:orbital_astro, :orbital_mission_analysis, :orbital_reflector]

    for file <- ["crates/members", "tools/check_portable_targets", "tools/cargo_consumer_deps"] do
      assert direct.(file) == [:cargo, :orbital_workspace_tools]
    end

    assert direct.("crates/orbital_events_access/src/ground.rs") == [:cargo, :orbital_events]
    assert direct.("packages/orbital_events/native/access/src/lib.rs") == [:orbital_events]

    assert direct.("crates/orbital_astro_numerical/src/solver.rs") == [:cargo, :orbital_astro]

    for name <- @astro_names do
      expected = [
        :cargo,
        :orbital_astro,
        :orbital_attitude,
        :orbital_coverage,
        :orbital_events,
        :orbital_mission_analysis,
        :orbital_reflector
      ]

      expected =
        if name == "orbital_orientation",
          do: Enum.sort([:orbital_estimation | expected]),
          else: expected

      assert direct.("crates/#{name}/src/module.rs") == expected

      for path <- ["src/lib.rs", "Cargo.toml"] do
        assert direct.("crates/#{name}/#{path}") == expected ++ [:orbital_workspace_tools]
      end
    end

    # The prescribed phase is attitude-owned. Its only Mix consumers are
    # the Mission Analysis adapters, through solar or screened replay.
    assert direct.("crates/orbital_attitude_phase/src/lib.rs") ==
             [:cargo, :orbital_mission_analysis, :orbital_workspace_tools]

    assert direct.("crates/orbital_attitude_articulation/src/lib.rs") ==
             [:cargo, :orbital_mission_analysis, :orbital_workspace_tools]

    for name <-
          ~w(power_balance battery_circuit power_loop electrothermal mesh hold solar thermal articulated) do
      assert direct.("crates/orbital_mission_analysis_#{name}/src/lib.rs") ==
               [:cargo, :orbital_mission_analysis, :orbital_workspace_tools]
    end

    assert direct.("crates/orbital_reflector_illumination/src/search.rs") ==
             [:cargo, :orbital_reflector]

    assert direct.("crates/README.md") == []
    assert direct.("crates/unlisted/Cargo.toml") == [:cargo, :orbital_workspace_tools]

    for file <- ["ground.exs", "src/resources.0", "src/main.rs"] do
      assert direct.("examples/propagation_replay_consumer/#{file}") ==
               [:cargo, :orbital_mission_analysis, :orbital_studies]
    end

    assert direct.("examples/shadow_continuity_consumer/src/main.rs") ==
             [:cargo, :orbital_resources]

    assert direct.("examples/resource_replay_consumer/src/cases.txt") ==
             [:cargo, :orbital_mission_analysis]

    for input <- ~w(frames resources) do
      assert direct.("examples/propagation_replay_consumer/src/#{input}.820497600") ==
               [:cargo, :orbital_dynamics, :orbital_mission_analysis, :orbital_studies]
    end

    for file <- ~w(main.rs dense.rs arcs.txt fixes.txt expected.txt) do
      assert direct.("examples/navigation_replay_consumer/src/#{file}") == [
               :cargo,
               :orbital_dynamics
             ]
    end

    for file <-
          ~w(main.rs observer.rs policy.rs sensors.rs recording.rs evaluate.rs trace.rs scenario.rs evidence.rs advisory.rs review.rs cases.txt expected.txt SHA256SUMS) do
      assert direct.("examples/fixed_observation_consumer/src/#{file}") == [
               :cargo,
               :orbital_dynamics
             ]
    end

    for file <- ~w(main.rs navigation.rs design.rs evaluation.rs trace.txt epochs.txt) do
      assert direct.("examples/navigation_maneuver_consumer/src/#{file}") == [
               :cargo,
               :orbital_dynamics
             ]
    end

    assert direct.("examples/contested_schedule_consumer/src/calendar.txt") == [
             :cargo,
             :orbital_dynamics
           ]

    assert direct.("examples/mission_planning/scenarios/battery") == [:cargo, :orbital_dynamics]

    for file <- [
          "examples/attitude_simulation_consumer/src/main.rs",
          "examples/attitude_simulation_consumer/src/measured.rs",
          "examples/attitude_slew_consumer/src/main.rs",
          "examples/attitude_envelope_consumer/src/main.rs",
          "examples/attitude_agility_consumer/src/main.rs",
          "examples/attitude_control_consumer/src/main.rs",
          "tools/test_rust",
          "tools/check_rust_consumers",
          "examples/contact_network_consumer/src/main.rs",
          "examples/contact_contention_consumer/src/main.rs",
          "examples/campaign_feasibility_consumer/src/main.rs",
          "examples/campaign_strategy_consumer/src/main.rs",
          "examples/replanning_repair_consumer/src/main.rs",
          "examples/candidate_ranking_consumer/src/main.rs",
          "examples/search_generation_consumer/src/main.rs",
          "examples/shared_demand_consumer/src/main.rs",
          "examples/estimation_filter_consumer/src/main.rs",
          "examples/estimation_fit_consumer/src/main.rs",
          "examples/estimation_measurement_consumer/src/main.rs",
          "examples/contact_capacity_consumer/src/main.rs",
          "examples/link_pass_consumer/src/main.rs",
          "examples/access_windows_consumer/src/main.rs",
          "examples/power_loop_consumer/src/main.rs",
          "examples/articulated_array_consumer/src/main.rs",
          "examples/platform_illumination_consumer/src/main.rs",
          "examples/platform_illumination_consumer/src/bus.rs",
          "examples/platform_illumination_consumer/src/generation.rs",
          "examples/platform_illumination_consumer/src/screened.rs",
          "examples/ephemeris_consumer/src/main.rs",
          "examples/numerical_consumer/src/main.rs",
          "examples/body_gravity_consumer/src/main.rs",
          "examples/earth_frame_consumer/src/main.rs",
          "examples/moving_frame_consumer/src/main.rs",
          "examples/solar_array_consumer/src/main.rs",
          "examples/battery_consumer/src/main.rs",
          "examples/energy_consumer/src/main.rs",
          "examples/resource_projection_consumer/src/main.rs",
          "examples/data_storage_consumer/src/main.rs",
          "examples/thermal_network_consumer/src/main.rs",
          "examples/timeline_consumer/src/main.rs",
          "examples/sgp4_consumer/src/main.rs",
          "examples/grabitate_consumer/src/main.rs",
          "examples/orbita_consumer/src/main.rs",
          "examples/orbit_clock_consumer/src/main.rs",
          "examples/orbit_direct_consumer/src/main.rs",
          "examples/gravity_consumer/src/main.rs",
          "examples/surface_forces_consumer/src/main.rs",
          "examples/astro_consumer/src/main.rs"
        ] do
      assert direct.(file) == [:cargo]
    end

    assert direct.("packages/orbital_estimation/test/fixtures/full_force_pv.csv") ==
             [:cargo, :orbital_bench, :orbital_dynamics, :orbital_estimation]

    assert direct.("examples/maneuver_budget_consumer/src/main.rs") == [
             :cargo,
             :orbital_maneuver_design
           ]

    for file <- ["src/main.rs", "src/reference.txt"] do
      assert direct.("examples/maneuver_targeting_consumer/#{file}") == [
               :cargo,
               :orbital_maneuver_design
             ]
    end

    assert direct.("packages/orbital_maneuver_design/native/maneuver_design/src/lib.rs") == [
             :orbital_maneuver_design
           ]

    assert direct.("crates/orbital_maneuver_design_budget/src/lib.rs") == [
             :cargo,
             :orbital_maneuver_design,
             :orbital_workspace_tools
           ]

    assert direct.("crates/orbital_maneuver_design_targeting/src/lib.rs") == [
             :cargo,
             :orbital_maneuver_design,
             :orbital_workspace_tools
           ]

    assert direct.("packages/orbital_link/native/pass_capacity/src/lib.rs") == [:orbital_link]
    assert direct.("crates/orbital_link_pass/src/radio.rs") == [:cargo, :orbital_link]

    assert direct.("examples/propulsion_consumer/src/main.rs") == [:cargo, :orbital_propulsion]

    assert direct.("crates/orbital_propulsion_system/src/lib.rs") ==
             [:cargo, :orbital_maneuver_design, :orbital_propulsion, :orbital_workspace_tools]

    assert direct.("packages/orbital_propulsion/native/propulsion/src/lib.rs") ==
             [:orbital_propulsion]

    assert direct.("crates/orbital_foundation_rotation/src/lib.rs") ==
             [
               :cargo,
               :orbital_attitude,
               :orbital_bench,
               :orbital_link,
               :orbital_maneuver_design,
               :orbital_mission_analysis,
               :orbital_propulsion,
               :orbital_workspace_tools
             ]

    assert direct.("crates/orbital_attitude_vehicle/src/lib.rs") ==
             [:cargo, :orbital_attitude, :orbital_bench, :orbital_workspace_tools]

    assert direct.("crates/orbital_attitude_test_support/src/json.rs") ==
             [:cargo, :orbital_attitude, :orbital_bench]

    assert direct.("crates/orbital_attitude_control/src/config.rs") ==
             [:cargo, :orbital_attitude, :orbital_bench]
  end

  test "portable sources, external inputs, manifests and shared dependencies select their consumers" do
    root = Repo.root!()
    projects = Packages.discover(root)

    select = fn source ->
      TestPlan.select(root, projects, source).entries |> Enum.map(& &1.name)
    end

    for file <- [
          "crates/orbital_mission_analysis_thermal/src/lib.rs",
          "packages/orbital_mission_analysis/test/fixtures/thermal_network.txt"
        ] do
      selected = select.({:files, [file]})
      assert [:cargo, :orbital_mission_analysis, :orbital_mission_reference] -- selected == []
      refute :orbital_astro in selected
    end

    feasibility = select.({:files, ["crates/orbital_campaign_feasibility/src/lib.rs"]})

    assert [:cargo, :orbital_campaign, :orbital_replanning, :orbital_workspace_tools] --
             feasibility == []

    refute :orbital_optimization in feasibility

    strategy = select.({:files, ["crates/orbital_campaign_strategy/src/lib.rs"]})

    assert [:cargo, :orbital_campaign, :orbital_replanning, :orbital_workspace_tools] --
             strategy == []

    refute :orbital_optimization in strategy

    ranking = select.({:files, ["crates/orbital_optimization_ranking/src/lib.rs"]})

    assert [:cargo, :orbital_optimization, :orbital_campaign, :orbital_workspace_tools] -- ranking ==
             []

    refute :orbital_astro in ranking

    packing = select.({:files, ["crates/orbital_contacts_capacity/src/lib.rs"]})

    assert [
             :cargo,
             :orbital_contacts,
             :orbital_campaign,
             :orbital_replanning,
             :orbital_workspace_tools
           ] -- packing == []

    assert packing == select.({:files, ["crates/orbital_contacts_network/src/lib.rs"]})
    assert packing == select.({:files, ["crates/orbital_contacts_contention/src/lib.rs"]})
    refute :orbital_astro in packing

    for file <- [
          "crates/orbital_mission_analysis_timeline/src/lib.rs",
          "crates/orbital_mission_analysis_scheduling/src/lib.rs",
          "packages/orbital_mission_analysis/test/fixtures/timeline.txt"
        ] do
      selected = select.({:files, [file]})
      assert [:cargo, :orbital_mission_analysis, :orbital_mission_reference] -- selected == []
      refute :orbital_data_storage in selected
    end

    adapter = select.({:files, ["packages/orbital_mission_analysis/native/timeline/src/lib.rs"]})
    assert :orbital_mission_analysis in adapter
    refute :cargo in adapter

    agility = select.({:files, ["crates/orbital_attitude_agility/src/lib.rs"]})

    assert [:cargo, :orbital_attitude, :orbital_mission_analysis, :orbital_workspace_tools] --
             agility == []

    assert :orbital_campaign in TestPlan.cargo_owners(["crates/orbital_data_storage_recorder"])

    for file <- [
          "crates/orbital_data_storage_ledger/src/lib.rs",
          "crates/orbital_data_storage_recorder/src/lib.rs",
          "packages/orbital_data_storage/test/fixtures/recorder.txt"
        ] do
      selected = select.({:files, [file]})

      assert [:cargo, :orbital_data_storage, :orbital_resources, :orbital_mission_analysis] --
               selected == []
    end

    for file <- [
          "crates/orbital_resources_energy/src/lib.rs",
          "crates/orbital_resources_projection/src/lib.rs",
          "packages/orbital_resources/test/fixtures/projection.txt",
          "packages/orbital_resources/test/fixtures/energy.txt"
        ] do
      selected = select.({:files, [file]})
      assert [:cargo, :orbital_resources, :orbital_dynamics] -- selected == []
      refute :orbital_data_storage in selected
    end

    sgp4 = select.({:files, ["crates/orbital_sgp4_model/src/lib.rs"]})
    assert [:cargo, :orbital_sgp4, :orbital_dynamics, :orbital_workspace_tools] -- sgp4 == []
    refute :orbital_astro in sgp4

    replay = "packages/orbital_bench/native/observation"

    for path <- ~w(src/main.rs fixtures/input.bin fixtures/output.bin fixtures/truth.bin) do
      names = select.({:files, [Path.join(replay, path)]})
      assert [:cargo, :orbital_bench, :orbital_dynamics] -- names == []
      refute :orbital_attitude in names
    end

    for {from, to, _} <- TestPlan.cargo_edges(), from == replay do
      assert :orbital_bench in TestPlan.cargo_owners([to])
    end

    for family <- ~w(neurri denbora ardatz grabitate orbita), file <- ~w(Cargo.toml src/lib.rs) do
      names = select.({:files, ["crates/#{family}/#{file}"]})
      assert Enum.sort(names) == [:cargo, :orbital_workspace_tools]
    end

    for file <- ~w(
          crates/neurri/tests/inputs.rs
          crates/denbora/src/tests.rs
          crates/ardatz/tests/motion.rs
          crates/orbita/tests/propagation.rs
          crates/orbita/src/error.rs
          crates/grabitate/tests/law.rs
          crates/grabitate/src/arithmetic.rs
        ) do
      assert select.({:files, [file]}) == [:cargo]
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
          {:files, ["crates/orbital_foundation_rotation/src/lib.rs"]},
          {:files, ["crates/orbital_attitude_simulation/src/step.rs"]},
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

      assert :orbital_astro in names
    end

    consumers = [
      :orbital_attitude,
      :orbital_coverage,
      :orbital_mission_analysis,
      :orbital_reflector
    ]

    for name <- [
          "orbital_astro_ephemeris",
          "orbital_astro_forces",
          "orbital_astro_gravity",
          "orbital_astro_surface_forces" | @astro_names
        ] do
      names = select.({:files, ["crates/#{name}/src/lib.rs"]})
      assert [:orbital_mission_reference | consumers] -- names == []
    end

    assert :cargo in select.({:names, ["astro"]})

    direct =
      TestPlan.select(root, projects, {:files, ["tools/build_rust_nif"]}, dependents: false)

    assert consumers -- Enum.map(direct.entries, & &1.name) == []
    refute :cargo in select.({:files, ["packages/orbital_sgp4/lib/example.ex"]})
  end
end
