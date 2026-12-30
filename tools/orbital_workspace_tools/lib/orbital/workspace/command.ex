defmodule Orbital.Workspace.Command do
  @moduledoc false

  @unset [{"MIX_ENV", nil}, {"MIX_EXS", nil}, {"MIX_BUILD_PATH", nil}, {"MIX_DEPS_PATH", nil}]

  def run(dir, cmd, args, into, env \\ []) do
    case System.find_executable(cmd) do
      nil ->
        Enum.into(["#{cmd} not found on PATH\n"], into)
        127

      executable ->
        {_out, status} =
          System.cmd(executable, args,
            cd: dir,
            into: into,
            stderr_to_stdout: true,
            env: env ++ @unset
          )

        status
    end
  end
end
