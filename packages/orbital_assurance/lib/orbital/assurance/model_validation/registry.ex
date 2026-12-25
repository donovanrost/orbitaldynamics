defmodule Orbital.Assurance.ModelValidation.Registry do
  @moduledoc """
  The catalogue of model-validation records.

  This package owns no records. Every loaded application contributes its own by
  listing `Orbital.Assurance.ModelValidation.Provider` modules under the
  `:model_validation_providers` application environment key. Nothing here
  depends on those packages, and an entry is visible as soon as its application
  is loaded, which Mix guarantees for every dependency.
  """

  @env_key :model_validation_providers

  @doc "Every registered record by stable id."
  @spec all() :: %{String.t() => map()}
  def all do
    providers()
    |> Enum.flat_map(& &1.records())
    |> Map.new(&{Map.fetch!(&1, "id"), &1})
  end

  @doc "Fetches one record by stable id or implementation module."
  @spec fetch(String.t() | module()) :: {:ok, map()} | :error
  def fetch(id) when is_binary(id), do: Map.fetch(all(), id)

  def fetch(module) when is_atom(module) do
    with {:ok, id} <- Map.fetch(implementation_ids(), module) do
      fetch(id)
    end
  end

  @doc "Implementation module => record id, for every registered implementation."
  @spec implementation_ids() :: %{module() => String.t()}
  def implementation_ids, do: merged(:implementation_ids)

  @doc "Result-set output name => record id."
  @spec output_ids() :: %{(atom() | String.t()) => String.t()}
  def output_ids, do: merged(:output_ids)

  @doc false
  def result_set_context do
    providers = providers()

    # Capture each provider once so selection and lookup see the same records.
    {registry, projectors} =
      for provider <- providers, record <- provider.records(), reduce: {%{}, %{}} do
        {registry, projectors} ->
          registry = Map.put(registry, Map.fetch!(record, "id"), record)

          if record["refines"] && function_exported?(provider, :validation_parameters, 2) do
            {registry, Map.put(projectors, record["refines"], {record, provider})}
          else
            {registry, projectors}
          end
      end

    {registry, merged(:implementation_ids, providers), merged(:output_ids, providers), projectors}
  end

  defp merged(callback, providers \\ providers()) do
    providers
    |> Enum.filter(&function_exported?(&1, callback, 0))
    |> Enum.reduce(%{}, &Map.merge(&2, apply(&1, callback, [])))
  end

  # Providers of every loaded application, in application-name order.
  @spec providers() :: [module()]
  defp providers do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.flat_map(&Application.get_env(&1, @env_key, []))
    |> Enum.uniq()
    |> Enum.filter(&Code.ensure_loaded?/1)
  end
end
