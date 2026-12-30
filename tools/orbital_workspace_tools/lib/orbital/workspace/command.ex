defmodule Orbital.Workspace.Command do
  @moduledoc false

  alias Orbital.Workspace.BuildCache

  @unset [{"MIX_ENV", nil}, {"MIX_EXS", nil}, {"MIX_BUILD_PATH", nil}, {"MIX_DEPS_PATH", nil}]

  def run(dir, cmd, args, into, env \\ []) do
    case System.find_executable(cmd) do
      nil ->
        Enum.into(["#{cmd} not found on PATH\n"], into)
        127

      executable ->
        pending = prepare(dir, cmd, args)

        {_out, status} =
          System.cmd(executable, args,
            cd: dir,
            into: into,
            stderr_to_stdout: true,
            env: env ++ @unset
          )

        if status == 0, do: BuildCache.record(pending)
        status
    end
  end

  # The gate compiles dev before format and layers. Both runners use test
  # exactly once per project, including apps with a custom test alias.
  defp prepare(dir, "mix", ["compile" | _]), do: BuildCache.prepare(dir, :dev)

  defp prepare(dir, "mix", ["test" | _]) do
    if Path.basename(dir) == "orbital_workspace_tools",
      do: [],
      else: BuildCache.prepare(dir, :test)
  end

  defp prepare(_, _, _), do: []
end
