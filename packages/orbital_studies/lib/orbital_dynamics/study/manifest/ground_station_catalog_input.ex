defmodule OrbitalDynamics.Study.Manifest.GroundStationCatalogInput do
  @moduledoc false

  alias OrbitalDynamics.SurfaceSite
  alias OrbitalDynamics.Study.Manifest.{InputField, Sections}

  def parse(%{"ground_stations" => [_ | _] = station_specs}) do
    parse_ground_stations(station_specs, "ground_stations")
  end

  def parse(%{"ground_stations" => stations}) when not is_list(stations),
    do: {:error, {:invalid_field, "ground_stations"}}

  def parse(source) do
    case Sections.ground_stations(source) do
      :none -> {:ok, []}
      result -> result
    end
  end

  @doc false
  def parse_ground_stations(station_specs, field) when is_list(station_specs) do
    station_specs
    |> Enum.reduce_while({:ok, []}, fn station_spec, {:ok, stations} ->
      case ground_station(station_spec, field) do
        {:ok, station} -> {:cont, {:ok, stations ++ [station]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  def parse_ground_stations(:invalid, field), do: {:error, {:invalid_field, field}}

  defp ground_station(%{} = spec, _field) do
    with {:ok, id} <- InputField.required(spec, "id"),
         {:ok, latitude_deg} <- InputField.required_number(spec, "latitude_deg"),
         {:ok, longitude_deg} <- InputField.required_number(spec, "longitude_deg"),
         {:ok, altitude_km} <- InputField.optional_number(spec, "altitude_km"),
         {:ok, minimum_elevation_deg} <-
           InputField.optional_number(spec, "minimum_elevation_deg") do
      {:ok,
       SurfaceSite.new!(
         id,
         latitude_deg,
         longitude_deg,
         compact_keyword(
           altitude_km: altitude_km,
           minimum_elevation_deg: minimum_elevation_deg
         )
       )}
    end
  end

  defp ground_station(_spec, field), do: {:error, {:invalid_field, field}}

  defp compact_keyword(keyword) do
    Enum.reject(keyword, fn {_key, value} -> is_nil(value) end)
  end
end
