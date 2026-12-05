defmodule OrbitalDynamics.Study.Manifest.Sections do
  @moduledoc """
  The registered `OrbitalDynamics.Study.Manifest.Section` modules.

  Sections are listed under the `:study_manifest_sections` application
  environment key of any loaded application, so the manifest loader never names
  a concrete section.
  """

  @env_key :study_manifest_sections

  @doc "Every registered section module, in application-name order."
  @spec all() :: [module()]
  def all do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.flat_map(&Application.get_env(&1, @env_key, []))
  end

  @doc "Scenarios contributed by every section."
  @spec scenarios(map(), OrbitalDynamics.CentralBody.t()) ::
          {:ok, [OrbitalDynamics.Scenario.t()]} | {:error, term()}
  def scenarios(source, central_body) do
    reduce(fn section, acc ->
      with {:ok, scenarios} <- section.scenarios(source, central_body),
           do: {:ok, acc ++ scenarios}
    end)
  end

  @doc "Study metadata entries contributed by every section, as `[{key, metadata}]`."
  @spec metadata(map()) :: {:ok, [{String.t(), map()}]} | {:error, term()}
  def metadata(source) do
    reduce(fn section, acc ->
      case section.metadata(source) do
        {:ok, nil} -> {:ok, acc}
        {:ok, metadata} -> {:ok, acc ++ [{section.key(), metadata}]}
        {:error, reason} -> {:error, reason}
      end
    end)
  end

  @doc "Ground stations derived by the first section that supplies them, or `:none`."
  @spec ground_stations(map()) :: {:ok, list()} | {:error, term()} | :none
  def ground_stations(source), do: first(:ground_stations, source)

  @doc "Targets derived by the first section that supplies them, or `:none`."
  @spec targets(map()) :: {:ok, list()} | {:error, term()} | :none
  def targets(source), do: first(:targets, source)

  defp first(callback, source) do
    Enum.reduce_while(all(), :none, fn section, :none ->
      Code.ensure_loaded(section)

      if function_exported?(section, callback, 1) do
        case apply(section, callback, [source]) do
          :none -> {:cont, :none}
          result -> {:halt, result}
        end
      else
        {:cont, :none}
      end
    end)
  end

  defp reduce(fun) do
    Enum.reduce_while(all(), {:ok, []}, fn section, {:ok, acc} ->
      case fun.(section, acc) do
        {:ok, acc} -> {:cont, {:ok, acc}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end
end
