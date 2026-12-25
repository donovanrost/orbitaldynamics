defmodule Mix.Tasks.Orbital.Dataset.Seal do
  use Mix.Task
  @shortdoc "Check regenerated members with --check or seal an intentional change"
  @impl true
  def run(["--check", dir]) do
    case Orbital.Artifact.Dataset.Bundle.check(dir) do
      :ok -> :ok
      {:error, errors} -> Mix.raise(Enum.map_join(List.wrap(errors), "\n", &inspect/1))
    end
  end

  def run([dir]) do
    dir
    |> Path.expand()
    |> Orbital.Artifact.Dataset.Bundle.seal!()
    |> inspect(limit: :infinity)
    |> Mix.shell().info()
  end
end
