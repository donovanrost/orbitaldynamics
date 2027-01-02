defmodule Orbital.Workspace.CargoConsumerTest do
  use ExUnit.Case, async: true

  alias Orbital.Workspace.Repo

  @rows """
  portable orbital_a 1.91 crates/fam
  host orbital_b 1.91 crates/fam/fam-part
  portable orbital_a 1.91 crates/fam/fam-other
  support orbital_a 1.91 crates/fam/fam-support
  portable orbital_x 1.91 crates/orbital_x
  """

  setup %{tmp_dir: tmp} do
    root = Path.join(tmp, "workspace")
    File.mkdir_p!(Path.join(root, "tools"))
    File.mkdir_p!(Path.join(root, "crates"))
    File.write!(Path.join(root, "crates/members"), @rows)

    for tool <- ~w(cargo_consumer_deps check_portable_targets) do
      File.cp!(Path.join([Repo.root!(), "tools", tool]), Path.join([root, "tools", tool]))
    end

    %{root: root}
  end

  @moduletag :tmp_dir

  test "Thumb includes portable and support packages at either depth", %{root: root} do
    {list, 0} = System.cmd(Path.join(root, "tools/check_portable_targets"), ["--list"])
    assert String.split(list) == ~w(fam fam-other fam-support orbital_x)
  end

  test "missing and ambiguous consumer paths fail in both modes", %{root: root} do
    File.write!(Path.join(root, "crates/members"), "host orbital_a 1.91 crates/fam-part\n", [
      :append
    ])

    for rev <- ["", "HEAD"], name <- ["absent", "fam-part"] do
      assert {_, 1} =
               System.cmd(Path.join(root, "tools/cargo_consumer_deps"), [rev, name],
                 stderr_to_stdout: true
               )
    end
  end

  test "Cargo resolves local and pinned Git dependencies to the same family members", %{
    root: root,
    tmp_dir: tmp
  } do
    dirs = for row <- String.split(@rows, "\n", trim: true), do: List.last(String.split(row))

    File.write!(
      Path.join(root, "Cargo.toml"),
      "[workspace]\nresolver = \"2\"\nmembers = #{inspect(dirs)}\n"
    )

    edges = %{
      "fam-part" => ~s(fam = { path = ".." }),
      "fam" => ~s(fam-other = { path = "fam-other" })
    }

    for dir <- dirs do
      name = Path.basename(dir)
      write_package(Path.join(root, dir), name, Map.get(edges, name, ""))
    end

    git = fn args ->
      {output, 0} = System.cmd("git", args, cd: root, stderr_to_stdout: true)
      String.trim(output)
    end

    git.(~w(init -q))
    git.(~w(add Cargo.toml crates))

    git.(
      ~w(-c user.name=Fixture -c user.email=fixture@example.invalid commit --no-gpg-sign -qm fixture)
    )

    head = git.(~w(rev-parse HEAD))

    for rev <- ["", head] do
      app = Path.join(tmp, "client-" <> rev)
      names = Enum.map(dirs, &Path.basename/1)
      {deps, 0} = System.cmd(Path.join(root, "tools/cargo_consumer_deps"), [rev | names])
      write_package(app, "client", deps)

      # As in check_rust_consumers, keep toolchain proxies visible with an empty cache.
      home = Path.join(app, "cargo")
      File.mkdir_p!(home)
      bin = Path.join(System.get_env("CARGO_HOME", Path.expand("~/.cargo")), "bin")

      if File.exists?(Path.join(bin, "cargo")),
        do: File.ln_s!(Path.expand(bin), Path.join(home, "bin"))

      env = [
        {"CARGO_HOME", home},
        {"CARGO_TARGET_DIR", Path.join(app, "target")},
        {"GIT_ALLOW_PROTOCOL", "file"},
        {"CARGO_NET_GIT_FETCH_WITH_CLI", "true"}
      ]

      cargo = fn args -> System.cmd("cargo", args, cd: app, env: env) end
      if rev != "", do: assert(match?({_, 0}, cargo.(["fetch"])))
      {json, 0} = cargo.(~w(metadata --format-version 1 --offline))
      metadata = JSON.decode!(json)
      packages = Map.new(metadata["packages"], &{&1["name"], &1})
      assert map_size(packages) == length(metadata["packages"])
      assert map_size(packages) == length(dirs) + 1

      nodes = Map.new(metadata["resolve"]["nodes"], &{&1["id"], &1["dependencies"]})
      client_deps = Map.fetch!(nodes, packages["client"]["id"])

      for {from, to} <- [{"fam-part", "fam"}, {"fam", "fam-other"}] do
        id = packages[to]["id"]
        assert id in client_deps
        assert Map.fetch!(nodes, packages[from]["id"]) == [id]
      end

      for dir <- dirs do
        package = Map.fetch!(packages, Path.basename(dir))
        assert String.ends_with?(package["manifest_path"], "/" <> dir <> "/Cargo.toml")

        if rev == "" do
          assert package["source"] == nil
        else
          assert String.ends_with?(package["source"], "#" <> head)
        end
      end
    end
  end

  defp write_package(dir, name, deps) do
    File.mkdir_p!(Path.join(dir, "src"))
    File.touch!(Path.join(dir, "src/lib.rs"))

    File.write!(Path.join(dir, "Cargo.toml"), """
    [package]
    name = "#{name}"
    version = "0.1.0"
    edition = "2021"
    #{if name == "client", do: "[workspace]", else: ""}
    [dependencies]
    #{deps}
    """)
  end
end
