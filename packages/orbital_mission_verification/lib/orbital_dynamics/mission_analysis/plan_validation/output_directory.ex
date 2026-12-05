defmodule OrbitalDynamics.MissionAnalysis.PlanValidation.OutputDirectory do
  @moduledoc """
  Output-directory guard for the validate task: refuses inputs, existing files and symlinks.

  An intentional copy of the reference app's `PlanRevision.Files` so the independent checker's
  task depends on no engine or reference module.
  """
  def directory!(directory, names, inputs) do
    directory = canonical(Path.expand(directory))
    inputs = Enum.map(inputs, &canonical(Path.expand(&1)))

    for name <- names do
      path = Path.join(directory, name)
      if path in inputs, do: Mix.raise("validation output must not overwrite an input")

      if File.exists?(path),
        do: Mix.raise("validation outputs already exist; choose a fresh output directory")

      case File.lstat(path) do
        {:ok, %{type: :symlink}} -> Mix.raise("validation output files must not be symlinks")
        _ -> :ok
      end
    end

    directory
  end

  defp canonical(path, n \\ 0)
  defp canonical(_, n) when n > 64, do: Mix.raise("validation path contains a symlink cycle")
  defp canonical("/", _), do: "/"

  defp canonical(path, n) do
    parent = canonical(Path.dirname(path), n)
    result = Path.join(parent, Path.basename(path))

    case File.read_link(result) do
      {:ok, target} -> canonical(Path.expand(target, parent), n + 1)
      _ -> result
    end
  end
end
