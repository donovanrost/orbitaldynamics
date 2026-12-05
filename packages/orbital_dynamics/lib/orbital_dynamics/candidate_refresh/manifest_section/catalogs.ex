defmodule OrbitalDynamics.CandidateRefresh.ManifestSection.Catalogs do
  @moduledoc false
  # Ground station and target catalogs a `candidate_refresh` section derives from
  # its mission state when the manifest does not list them itself.

  alias OrbitalDynamics.CandidateRefresh.ManifestSection.RunInputSources
  alias OrbitalDynamics.Study.Manifest.{GroundStationCatalogInput, InputField, TargetCatalogInput}

  def ground_stations(%{"ground_stations" => [], "candidate_refresh" => %{} = refresh}) do
    case mission_state(refresh) do
      {:ok, mission_state} when map_size(mission_state) > 0 ->
        mission_state
        |> mission_state_ground_station_specs()
        |> GroundStationCatalogInput.parse_ground_stations(
          "candidate_refresh.mission_state.ground_stations"
        )

      _mission_state ->
        {:ok, []}
    end
  end

  def ground_stations(%{"candidate_refresh" => %{"mission_state" => %{} = mission_state}}) do
    mission_state
    |> mission_state_ground_station_specs()
    |> GroundStationCatalogInput.parse_ground_stations(
      "candidate_refresh.mission_state.ground_stations"
    )
  end

  def ground_stations(_source), do: :none

  def targets(%{"candidate_refresh" => %{"targets" => []} = refresh}) do
    case mission_state(refresh) do
      {:ok, mission_state} when map_size(mission_state) > 0 ->
        mission_state
        |> mission_state_target_specs()
        |> TargetCatalogInput.parse_targets("candidate_refresh.mission_state.targets")

      _mission_state ->
        {:ok, []}
    end
  end

  def targets(%{"candidate_refresh" => %{"targets" => target_specs}})
      when is_list(target_specs) do
    TargetCatalogInput.parse_targets(target_specs, "candidate_refresh.targets")
  end

  def targets(%{"candidate_refresh" => %{"targets" => _targets}}),
    do: {:error, {:invalid_field, "candidate_refresh.targets"}}

  def targets(%{"candidate_refresh" => %{"mission_state" => %{} = mission_state}}) do
    mission_state
    |> mission_state_target_specs()
    |> TargetCatalogInput.parse_targets("candidate_refresh.mission_state.targets")
  end

  def targets(_source), do: :none

  defp mission_state(%{"mission_state" => %{} = mission_state}), do: {:ok, mission_state}

  defp mission_state(%{"mission_state" => _mission_state}),
    do: {:error, {:invalid_field, "candidate_refresh.mission_state"}}

  defp mission_state(_refresh), do: {:ok, %{}}

  defp mission_state_target_specs(%{} = mission_state) do
    case mission_state_target_catalog_specs(mission_state) do
      :invalid ->
        :invalid

      catalog_specs ->
        case mission_state_objective_target_specs(mission_state) do
          :invalid when catalog_specs == [] -> :invalid
          :invalid -> catalog_specs
          objective_specs -> InputField.unique_specs_by_id(catalog_specs ++ objective_specs)
        end
    end
  end

  defp mission_state_target_catalog_specs(%{"targets" => target_specs})
       when is_list(target_specs) do
    target_specs
    |> Enum.map(&normalize_target_spec/1)
    |> InputField.unique_specs_by_id()
  end

  defp mission_state_target_catalog_specs(%{"targets" => _target_specs}), do: :invalid
  defp mission_state_target_catalog_specs(_mission_state), do: []

  defp mission_state_objective_target_specs(%{"objectives" => objectives})
       when is_list(objectives) do
    objectives
    |> Enum.flat_map(&RunInputSources.objective_target_specs/1)
    |> Enum.filter(fn
      %{"latitude_deg" => latitude_deg, "longitude_deg" => longitude_deg}
      when is_number(latitude_deg) and is_number(longitude_deg) ->
        true

      _target ->
        false
    end)
    |> InputField.unique_specs_by_id()
  end

  defp mission_state_objective_target_specs(%{"objectives" => _objectives}), do: :invalid
  defp mission_state_objective_target_specs(_mission_state), do: []

  defp normalize_target_spec(%{} = target) do
    target
    |> Map.put_new("id", Map.get(target, "target_id"))
    |> Map.put_new("minimum_elevation_deg", 10.0)
  end

  defp normalize_target_spec(target), do: target

  defp mission_state_ground_station_specs(%{} = mission_state) do
    case mission_state_ground_station_catalog_specs(mission_state) do
      :invalid ->
        :invalid

      catalog_specs ->
        case mission_state_ground_network_station_specs(mission_state) do
          :invalid when catalog_specs == [] -> :invalid
          :invalid -> catalog_specs
          network_specs -> InputField.unique_specs_by_id(catalog_specs ++ network_specs)
        end
    end
  end

  defp mission_state_ground_station_catalog_specs(%{"ground_stations" => station_specs})
       when is_list(station_specs),
       do: Enum.map(station_specs, &normalize_ground_station_spec/1)

  defp mission_state_ground_station_catalog_specs(%{"ground_stations" => _station_specs}),
    do: :invalid

  defp mission_state_ground_station_catalog_specs(_mission_state), do: []

  defp mission_state_ground_network_station_specs(%{"ground_network" => ground_network})
       when is_list(ground_network) do
    ground_network
    |> Enum.map(&normalize_ground_station_spec/1)
    |> Enum.filter(fn
      %{"latitude_deg" => latitude_deg, "longitude_deg" => longitude_deg}
      when is_number(latitude_deg) and is_number(longitude_deg) ->
        true

      _station ->
        false
    end)
    |> InputField.unique_specs_by_id()
  end

  defp mission_state_ground_network_station_specs(%{"ground_network" => _ground_network}),
    do: :invalid

  defp mission_state_ground_network_station_specs(_mission_state), do: []

  defp normalize_ground_station_spec(%{} = station) do
    station
    |> Map.put_new("id", Map.get(station, "ground_station_id") || Map.get(station, "station_id"))
    |> Map.put_new("minimum_elevation_deg", 5.0)
  end

  defp normalize_ground_station_spec(station), do: station
end
