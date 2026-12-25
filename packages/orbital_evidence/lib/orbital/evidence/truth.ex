defmodule Orbital.Evidence.Truth do
  @moduledoc "Pinned offline collections available to validation replay."
  alias Orbital.Artifact.Dataset.Bundle
  @root Path.expand("../../../..", __DIR__)
  @file_path Path.join(@root, "orbital_fixtures/standard_suites/index.json")
  @external_resource @file_path
  @index Map.new(JSON.decode!(File.read!(@file_path)), fn {id, row} ->
           {id, {row["path"], %{dataset: row["dataset"], sha256: row["sha256"]}}}
         end)

  @by_reference Map.new(@index, fn {_, {_, pin} = entry} -> {pin.dataset, entry} end)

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
      with {dir, pin} <- Map.get(@by_reference, ref),
           {:ok, _} <- Bundle.load(Path.join(@root, dir), pin) do
        {:cont, :ok}
      else
        nil -> {:halt, {:error, {:unregistered_dataset, ref}}}
        error -> {:halt, error}
      end
    end)
  end
end
