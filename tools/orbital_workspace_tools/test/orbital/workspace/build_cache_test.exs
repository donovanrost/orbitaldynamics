defmodule Orbital.Workspace.BuildCacheTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Orbital.Workspace.BuildCache

  defp write(dir, file, contents \\ "") do
    path = Path.join(dir, file)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, contents)
    path
  end

  defp build(app, env), do: app |> BuildCache.prepare(env) |> BuildCache.record(0)

  test "an interrupted refresh is retried even after rollback", %{
    app: app,
    tmp_dir: root
  } do
    build(app, :test)
    source = write(root, "packages/helper/lib/new.ex")
    assert [{_, :test, "workbench", _}] = BuildCache.prepare(app, :test)
    File.rm!(source)
    assert build(app, :test) == ["workbench"]
    assert build(app, :test) == []
  end

  setup %{tmp_dir: root} do
    app = Path.join(root, "apps/workbench")

    write(app, "mix.exs", ~S"""
    [app: :workbench,
    deps: [{:middle, path: "../../packages/middle"},
     {:helper, path: "../../packages/helper", only: :test},
     {:orbital_workspace_tools, path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}]]
    """)

    write(root, "packages/middle/mix.exs", ~S"""
    [{:leaf, path: "../leaf"}, {:ignored, path: "../ignored", only: :dev}]
    """)

    write(root, "packages/leaf/mix.exs")
    write(root, "packages/helper/mix.exs")
    write(root, "tools/orbital_workspace_tools/mix.exs")
    write(root, "crates/members")
    %{app: app, lib: Path.join(app, "_build/test/lib")}
  end

  test "records a completed failure but retries after a signal", %{app: app} do
    pending = BuildCache.prepare(app, :test)
    assert BuildCache.record(pending, 143) == []
    assert BuildCache.prepare(app, :test) == pending
    assert "workbench" in BuildCache.record(pending, 2)
    assert BuildCache.prepare(app, :test) == []
  end

  test "rejects a mismatched root before touching build outputs", %{app: app, lib: lib} do
    write(app, "mix.exs", "# app: :workbench,\n[app: :different]")
    assert_raise Mix.Error, ~r/expected a literal app: :workbench/, fn -> build(app, :dev) end
    refute File.exists?(Path.dirname(Path.dirname(lib)))
  end

  test "tracks each environment and only refreshes consumers", %{tmp_dir: root, app: app} do
    dev = ~w(leaf middle orbital_workspace_tools workbench)
    assert Enum.sort(build(app, :dev)) == dev
    assert Enum.sort(build(app, :test)) == ["helper" | dev]
    assert build(app, :test) == []

    write(app, "lib/own.ex")
    assert build(app, :test) == []
    path = write(root, "packages/leaf/lib/new.ex", "old")
    assert Enum.sort(build(app, :test)) == ~w(middle workbench)
    File.touch!(path)
    assert build(app, :test) == []
    File.write!(path, "new")
    assert Enum.sort(build(app, :test)) == ~w(middle workbench)
    File.rename!(path, path <> "s")
    assert Enum.sort(build(app, :test)) == ~w(middle workbench)
    File.rm!(path <> "s")
    assert Enum.sort(build(app, :test)) == ~w(middle workbench)
    assert Enum.sort(build(app, :dev)) == []
    write(root, "packages/helper/lib/new.ex")
    assert build(app, :dev) == []
    assert build(app, :test) == ["workbench"]
  end

  test "tracks compiler inputs and ignores installed native libraries", %{tmp_dir: root, app: app} do
    build(app, :test)

    for input <- ~w(mix.exs src/m.erl include/m.hrl priv/table config/config.exs) do
      write(root, "packages/helper/" <> input, "changed")
      assert build(app, :test) == ["workbench"]
    end

    write(root, "packages/helper/priv/kernel.so")
    write(root, "packages/helper/priv/kernel.so.abcdef")
    assert build(app, :test) == []
    write(root, "crates/members", "changed")
    assert build(app, :test) == ["workbench"]
    write(app, "mix.lock", "changed")
    assert length(build(app, :test)) == 5
  end

  test "removes stale compiler outputs and preserves unrelated files", %{app: app, lib: lib} do
    priv = write(app, "priv/keep.so", "native")

    stale =
      for dir <- ~w(ebin consolidated .mix), do: write(lib, "workbench/#{dir}/compile.stale")

    File.ln_s!(Path.dirname(priv), Path.join(lib, "workbench/priv"))
    failed = write(lib, "workbench/.mix/.mix_test_failures")
    hex = write(lib, "other/ebin/keep.beam")
    cargo = write(app, "_build/cargo/keep")

    build(app, :test)
    refute Enum.any?(stale, &File.exists?/1)
    assert File.read!(priv) == "native"
    assert File.exists?(failed)
    assert File.exists?(hex) and File.exists?(cargo)
    fresh = write(lib, "workbench/ebin/fresh.beam")
    assert build(app, :test) == []
    assert File.exists?(fresh)
  end

  test "refuses symlinked ancestors and stamps", %{tmp_dir: root, app: app} do
    target = Path.join(root, "outside")
    keep = write(target, "ebin/keep")

    for part <-
          ~w(_build _build/test _build/test/lib _build/test/lib/workbench _build/test/lib/workbench/.orbital-deps) do
      link = Path.join(app, part)
      File.mkdir_p!(Path.dirname(link))
      File.ln_s!(target, link)
      assert_raise Mix.Error, ~r/unsafe build/, fn -> build(app, :test) end
      assert File.exists?(keep)
      File.rm!(link)
    end
  end
end
