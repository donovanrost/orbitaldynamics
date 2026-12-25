defmodule Mix.Tasks.Orbital.Dataset.Seal do
  use Mix.Task
  @shortdoc "Refresh a reviewed dataset.json member list and print its new pin"
  @impl true
  def run([dir]) do
    dir
    |> Path.expand()
    |> Orbital.Artifact.Dataset.Bundle.seal!()
    |> inspect(limit: :infinity)
    |> Mix.shell().info()
  end
end
