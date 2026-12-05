defmodule Orbital.Evidence.ReferenceFixtures do
  @moduledoc """
  The curated reference fixtures: expected values for artifact contracts and physical models.

  Fixtures are data, stored as JSON under `priv/reference_fixtures/`, one file per family of
  fixtures, each mapping a stable fixture id to
  `%{"id", "model_id", "reference_case", "validation_level", "fixture_type", "inputs",
  "expected", "tolerances", "evidence", "known_limits"}`. `inputs.contract` names the artifact
  contract whose observations (`Orbital.Evidence.Observations`) are compared with `expected`.
  """

  @doc "All fixtures by id."
  @spec all() :: %{String.t() => map()}
  def all do
    case :persistent_term.get({__MODULE__, :all}, nil) do
      nil ->
        loaded = load()
        :persistent_term.put({__MODULE__, :all}, loaded)
        loaded

      loaded ->
        loaded
    end
  end

  @doc "Fetches one fixture by id."
  @spec fetch(String.t()) :: {:ok, map()} | :error
  def fetch(id) when is_binary(id), do: Map.fetch(all(), id)

  defp load do
    :orbital_evidence
    |> Application.app_dir("priv/reference_fixtures")
    |> Path.join("*.json")
    |> Path.wildcard()
    |> Enum.reduce(%{}, fn file, acc ->
      Map.merge(acc, file |> File.read!() |> JSON.decode!(), fn id, _a, _b ->
        raise "duplicate reference fixture #{id} in #{file}"
      end)
    end)
  end
end
