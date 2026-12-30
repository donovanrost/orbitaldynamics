defmodule Orbital.Workspace.CommandTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Orbital.Workspace.Command

  test "preserves arguments, working directory, combined output and status", %{tmp_dir: dir} do
    log = Path.join(dir, "log")
    File.write!(Path.join(dir, "marker"), "ok\n")

    script = ~S"""
    cat marker
    echo "$1 $EXTRA" >&2
    env | grep -E '^MIX_(ENV|EXS|BUILD_PATH|DEPS_PATH)='
    exit 9
    """

    env = for key <- ~w(MIX_ENV MIX_EXS MIX_BUILD_PATH MIX_DEPS_PATH EXTRA), do: {key, "value"}
    args = ["-c", script, "sh", "a * b"]
    assert Command.run(dir, "sh", args, File.stream!(log), env) == 9
    assert File.read!(log) == "ok\na * b value\n"
  end

  test "reports missing executables to the requested stream", %{tmp_dir: dir} do
    log = Path.join(dir, "log")
    assert Command.run(dir, "missing-orbital-command", [], File.stream!(log)) == 127
    assert File.read!(log) == "missing-orbital-command not found on PATH\n"
  end
end
