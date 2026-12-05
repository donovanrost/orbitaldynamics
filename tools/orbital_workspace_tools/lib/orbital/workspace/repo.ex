defmodule Orbital.Workspace.Repo do
  @moduledoc """
  Finds the workspace root and the projects below it.

  The root is the nearest ancestor directory that holds a `packages.exs` file. When there is
  none, the git top level is used. Projects are the directories `packages/*` and `apps/*`
  that contain a `mix.exs`.
  """

  @type project :: %{name: atom(), dir: Path.t(), kind: :package | :app}

  @doc "Finds the workspace root at or above `start` (default: the current directory)."
  @spec root(Path.t()) :: {:ok, Path.t()} | {:error, String.t()}
  def root(start \\ File.cwd!()) do
    start = Path.expand(start)

    case find_marker(start) do
      nil -> git_root(start)
      root -> {:ok, root}
    end
  end

  @doc "Like `root/1` but raises."
  @spec root!(Path.t()) :: Path.t()
  def root!(start \\ File.cwd!()) do
    case root(start) do
      {:ok, root} -> root
      {:error, message} -> raise Mix.Error, message: message
    end
  end

  @doc "The path of the package registry for `root`."
  @spec packages_file(Path.t()) :: Path.t()
  def packages_file(root), do: Path.join(root, "packages.exs")

  @doc "Lists the projects below `root`, sorted by name."
  @spec projects(Path.t()) :: [project()]
  def projects(root) do
    for {dir, kind} <- [{"packages", :package}, {"apps", :app}],
        path <- Path.wildcard(Path.join([root, dir, "*", "mix.exs"])),
        project_dir = Path.dirname(path) do
      %{name: project_dir |> Path.basename() |> String.to_atom(), dir: project_dir, kind: kind}
    end
    |> Enum.sort_by(& &1.name)
  end

  defp find_marker(dir) do
    cond do
      File.regular?(Path.join(dir, "packages.exs")) -> dir
      Path.dirname(dir) == dir -> nil
      true -> find_marker(Path.dirname(dir))
    end
  end

  defp git_root(start) do
    case System.cmd("git", ["rev-parse", "--show-toplevel"],
           cd: start,
           stderr_to_stdout: true
         ) do
      {out, 0} -> {:ok, String.trim(out)}
      _failed -> {:error, "no packages.exs found above #{start} and it is not inside a git repo"}
    end
  rescue
    _error -> {:error, "no packages.exs found above #{start}"}
  end
end
