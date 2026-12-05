defmodule OrbitalDynamics.Study.Manifest.TargetCatalogInput do
  @moduledoc false

  alias OrbitalDynamics.SurfaceSite

  alias OrbitalDynamics.Study.Manifest.{InputField, Sections}

  def parse(%{"campaign" => %{"targets" => target_specs}}) when is_list(target_specs) do
    parse_targets(target_specs, "campaign.targets")
  end

  def parse(%{"campaign" => %{"targets" => _targets}}),
    do: {:error, {:invalid_field, "campaign.targets"}}

  def parse(source) do
    case Sections.targets(source) do
      :none -> {:ok, []}
      result -> result
    end
  end

  @doc false
  def parse_targets(target_specs, field) when is_list(target_specs) do
    target_specs
    |> Enum.reduce_while({:ok, []}, fn target_spec, {:ok, targets} ->
      case target(target_spec, field) do
        {:ok, target} -> {:cont, {:ok, targets ++ [target]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  def parse_targets(:invalid, field), do: {:error, {:invalid_field, field}}

  defp target(%{} = spec, _field) do
    with {:ok, id} <- InputField.required(spec, "id"),
         {:ok, latitude_deg} <- InputField.required_number(spec, "latitude_deg"),
         {:ok, longitude_deg} <- InputField.required_number(spec, "longitude_deg"),
         {:ok, altitude_km} <- InputField.optional_number(spec, "altitude_km"),
         {:ok, minimum_elevation_deg} <-
           InputField.optional_number(spec, "minimum_elevation_deg"),
         {:ok, priority} <- InputField.optional_number(spec, "priority") do
      {:ok,
       SurfaceSite.new!(
         id,
         latitude_deg,
         longitude_deg,
         compact_keyword(
           altitude_km: altitude_km,
           minimum_elevation_deg: minimum_elevation_deg,
           priority: priority
         )
       )}
    end
  end

  defp target(_spec, field), do: {:error, {:invalid_field, field}}

  @doc false
  # The target description recorded in study metadata.
  def metadata(%{} = spec) do
    %{
      "id" => Map.get(spec, "id"),
      "latitude_deg" => Map.get(spec, "latitude_deg"),
      "longitude_deg" => Map.get(spec, "longitude_deg"),
      "altitude_km" => Map.get(spec, "altitude_km", 0.0),
      "minimum_elevation_deg" => Map.get(spec, "minimum_elevation_deg", 0.0),
      "priority" => Map.get(spec, "priority", 1.0)
    }
  end

  defp compact_keyword(keyword) do
    Enum.reject(keyword, fn {_key, value} -> is_nil(value) end)
  end
end
