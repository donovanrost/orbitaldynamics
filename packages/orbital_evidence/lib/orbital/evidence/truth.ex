defmodule Orbital.Evidence.Truth do
  @moduledoc "Pinned offline collections available to validation replay."
  alias Orbital.Artifact.Dataset.Bundle
  @root Path.expand("../../../..", __DIR__)
  @file_path Path.join(@root, "orbital_fixtures/standard_suites/index.json")
  @external_resource @file_path
  @index Map.new(JSON.decode!(File.read!(@file_path)), fn {id, row} ->
           {id, {row["path"], %{dataset: row["dataset"], sha256: row["sha256"]}}}
         end)

  def index, do: @index
  def pin(id), do: elem(Map.fetch!(@index, id), 1)
  def reference(id), do: pin(id).dataset
  def path(id), do: Path.join(@root, elem(Map.fetch!(@index, id), 0))
  def load!(id), do: Bundle.load!(path(id), pin(id))
  def load!(id, dir), do: Bundle.load!(dir, pin(id))

  def verify(refs) do
    refs
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn ref, :ok ->
      with %{"ref" => value} when is_binary(value) <- ref,
           [id, _] <- String.split(value, "@sha256:", parts: 2),
           {dir, pin} <- Map.get(@index, id),
           {:ok, bundle} <- Bundle.load(Path.join(@root, dir), pin),
           :ok <- Bundle.verify_ref(bundle, ref) do
        {:cont, :ok}
      else
        {:error, _} = error -> {:halt, error}
        _ -> {:halt, {:error, {:unregistered_dataset, ref}}}
      end
    end)
  end
end
