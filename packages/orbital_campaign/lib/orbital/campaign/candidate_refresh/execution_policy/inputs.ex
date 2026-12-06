defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Inputs do
  @moduledoc """
  Normalisation of spacecraft, station, initial-state, coverage and horizon inputs.
  """

  alias Orbital.Foundation.Vector3
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.JsonTerms
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec

  @central_body Spec.central_body()
  @coverage_keys Spec.coverage_keys()
  @duration_envelope Spec.duration_envelope()
  @initial_altitude_envelope Spec.initial_altitude_envelope()
  @initial_state_keys Spec.initial_state_keys()
  @output_step_s Spec.output_step_s()
  @spacecraft_keys Spec.spacecraft_keys()
  @spacecraft_numeric_envelope Spec.spacecraft_numeric_envelope()
  @state_numeric_envelope Spec.state_numeric_envelope()
  @station_keys Spec.station_keys()

  @doc false
  def normalize_optional_refresh_identity(nil), do: {:ok, nil}
  def normalize_optional_refresh_identity(%{} = refresh), do: {:ok, refresh}

  def normalize_optional_refresh_identity(_refresh),
    do: {:error, {:invalid_policy_input, :refresh_identity_input}}

  @doc false
  def normalize_optional_spacecraft(nil), do: {:ok, nil}
  def normalize_optional_spacecraft(value), do: normalize_spacecraft(value)

  defp normalize_spacecraft(%{} = spacecraft) do
    with :ok <- reject_unknown_keys(spacecraft, @spacecraft_keys, :spacecraft),
         {:ok, spacecraft_id} <-
           alias_value(spacecraft, ~w(spacecraft_id id), :required, :spacecraft_id),
         {:ok, scenario_id} <-
           alias_value(spacecraft, ["scenario_id"], :required, :scenario_id),
         {:ok, dry_mass_kg} <-
           alias_value(spacecraft, ~w(dry_mass_kg mass_kg), :required, :dry_mass_kg),
         {:ok, propellant_mass_kg} <-
           alias_value(
             spacecraft,
             ["propellant_mass_kg"],
             :required,
             :propellant_mass_kg
           ),
         {:ok, drag_area_m2} <-
           alias_value(spacecraft, ~w(drag_area_m2 area_m2), :required, :drag_area_m2),
         {:ok, drag_coefficient} <-
           alias_value(
             spacecraft,
             ["drag_coefficient"],
             :required,
             :drag_coefficient
           ),
         {:ok, spacecraft_id} <- stable_id(spacecraft_id, :spacecraft_id),
         {:ok, scenario_id} <- stable_id(scenario_id, :scenario_id),
         {:ok, dry_mass_kg} <-
           number(
             dry_mass_kg,
             0.0,
             @spacecraft_numeric_envelope.total_mass_kg.maximum,
             :dry_mass_kg
           ),
         {:ok, propellant_mass_kg} <-
           number(
             propellant_mass_kg,
             0.0,
             @spacecraft_numeric_envelope.total_mass_kg.maximum,
             :propellant_mass_kg
           ),
         :ok <- validate_total_mass(dry_mass_kg, propellant_mass_kg),
         {:ok, drag_area_m2} <-
           number(
             drag_area_m2,
             @spacecraft_numeric_envelope.drag_area_m2.minimum,
             @spacecraft_numeric_envelope.drag_area_m2.maximum,
             :drag_area_m2
           ),
         {:ok, drag_coefficient} <-
           number(
             drag_coefficient,
             @spacecraft_numeric_envelope.drag_coefficient.minimum,
             @spacecraft_numeric_envelope.drag_coefficient.maximum,
             :drag_coefficient
           ),
         :ok <- validate_asserted_total_mass(spacecraft, dry_mass_kg + propellant_mass_kg) do
      {:ok,
       %{
         "spacecraft_id" => spacecraft_id,
         "scenario_id" => scenario_id,
         "dry_mass_kg" => dry_mass_kg,
         "propellant_mass_kg" => propellant_mass_kg,
         "total_mass_kg" => dry_mass_kg + propellant_mass_kg,
         "drag_area_m2" => drag_area_m2,
         "drag_coefficient" => drag_coefficient
       }}
    end
  end

  defp normalize_spacecraft(_spacecraft), do: {:error, {:invalid_policy_input, :spacecraft}}

  @doc false
  def normalize_optional_station(nil), do: {:ok, nil}
  def normalize_optional_station(value), do: normalize_station(value)

  defp normalize_station(%{} = station) do
    with :ok <- reject_unknown_keys(station, @station_keys, :ground_station),
         {:ok, ground_station_id} <-
           alias_value(
             station,
             ~w(ground_station_id station_id id),
             :required,
             :ground_station_id
           ),
         {:ok, latitude_deg} <-
           alias_value(station, ["latitude_deg"], :required, :latitude_deg),
         {:ok, longitude_deg} <-
           alias_value(station, ["longitude_deg"], :required, :longitude_deg),
         {:ok, altitude_km} <-
           alias_value(station, ["altitude_km"], :required, :altitude_km),
         {:ok, minimum_elevation_deg} <-
           alias_value(
             station,
             ["minimum_elevation_deg"],
             :required,
             :minimum_elevation_deg
           ),
         {:ok, ground_station_id} <- stable_id(ground_station_id, :ground_station_id),
         {:ok, latitude_deg} <- number(latitude_deg, -90.0, 90.0, :latitude_deg),
         {:ok, longitude_deg} <- number(longitude_deg, -180.0, 180.0, :longitude_deg),
         {:ok, altitude_km} <- number(altitude_km, -1.0, 100.0, :altitude_km),
         {:ok, minimum_elevation_deg} <-
           number(minimum_elevation_deg, -90.0, 90.0, :minimum_elevation_deg) do
      {:ok,
       %{
         "ground_station_id" => ground_station_id,
         "latitude_deg" => latitude_deg,
         "longitude_deg" => longitude_deg,
         "altitude_km" => altitude_km,
         "minimum_elevation_deg" => minimum_elevation_deg
       }}
    end
  end

  defp normalize_station(_station), do: {:error, {:invalid_policy_input, :ground_station}}

  @doc false
  def normalize_optional_initial_state(nil), do: {:ok, nil}
  def normalize_optional_initial_state(value), do: normalize_initial_state(value)

  defp normalize_initial_state(%{} = state) do
    with :ok <- reject_unknown_keys(state, @initial_state_keys, :initial_state),
         {:ok, snapshot_id} <- alias_value(state, ["snapshot_id"], :required, :snapshot_id),
         {:ok, spacecraft_id} <-
           alias_value(state, ["spacecraft_id"], :required, :spacecraft_id),
         {:ok, scenario_id} <-
           alias_value(state, ["scenario_id"], :required, :scenario_id),
         {:ok, body} <- alias_value(state, ["body"], :required, :body),
         {:ok, frame} <- alias_value(state, ["frame"], :required, :frame),
         {:ok, time_scale} <- alias_value(state, ["time_scale"], :required, :time_scale),
         {:ok, epoch_s} <- alias_value(state, ["epoch_s"], :required, :epoch_s),
         {:ok, position_km} <-
           alias_value(state, ["position_km"], :required, :position_km),
         {:ok, velocity_km_s} <-
           alias_value(state, ["velocity_km_s"], :required, :velocity_km_s),
         {:ok, snapshot_id} <- stable_id(snapshot_id, :snapshot_id),
         {:ok, spacecraft_id} <- stable_id(spacecraft_id, :spacecraft_id),
         {:ok, scenario_id} <- stable_id(scenario_id, :scenario_id),
         :ok <- require_equal(body, "earth", {:unsupported_body, body}),
         :ok <-
           require_equal(
             frame,
             "earth_inertial_j2000",
             {:unsupported_frame, frame}
           ),
         :ok <-
           require_equal(time_scale, "tdb", {:unsupported_time_scale, time_scale}),
         {:ok, epoch_s} <-
           number(
             epoch_s,
             -@state_numeric_envelope.epoch_abs_max_s_since_j2000,
             @state_numeric_envelope.epoch_abs_max_s_since_j2000,
             :epoch_s
           ),
         {:ok, position_km} <-
           vector(
             position_km,
             @state_numeric_envelope.position_component_abs_max_km,
             :position_km
           ),
         {:ok, velocity_km_s} <-
           vector(
             velocity_km_s,
             @state_numeric_envelope.velocity_component_abs_max_km_s,
             :velocity_km_s
           ),
         :ok <- validate_altitude(position_km) do
      {:ok,
       %{
         "snapshot_id" => snapshot_id,
         "spacecraft_id" => spacecraft_id,
         "scenario_id" => scenario_id,
         "body" => "earth",
         "frame" => "earth_inertial_j2000",
         "time_scale" => "tdb",
         "epoch_s" => epoch_s,
         "position_km" => position_km,
         "velocity_km_s" => velocity_km_s
       }}
    end
  end

  defp normalize_initial_state(_state), do: {:error, {:invalid_policy_input, :initial_state}}

  @doc false
  def normalize_optional_coverage(nil), do: {:ok, nil}
  def normalize_optional_coverage(value), do: normalize_coverage(value)

  defp normalize_coverage(%{} = coverage) do
    with :ok <- reject_unknown_keys(coverage, @coverage_keys, :coverage),
         {:ok, starts_at_s} <-
           alias_value(coverage, ["starts_at_s"], :required, :starts_at_s),
         {:ok, ends_at_s} <- alias_value(coverage, ["ends_at_s"], :required, :ends_at_s),
         {:ok, output_step_s} <-
           alias_value(coverage, ["output_step_s"], :required, :output_step_s),
         {:ok, starts_at_s} <-
           number(
             starts_at_s,
             -@state_numeric_envelope.epoch_abs_max_s_since_j2000,
             @state_numeric_envelope.epoch_abs_max_s_since_j2000,
             :starts_at_s
           ),
         {:ok, ends_at_s} <-
           number(
             ends_at_s,
             -@state_numeric_envelope.epoch_abs_max_s_since_j2000,
             @state_numeric_envelope.epoch_abs_max_s_since_j2000,
             :ends_at_s
           ),
         {:ok, output_step_s} <-
           number(output_step_s, 0.0, @duration_envelope.maximum, :output_step_s),
         :ok <- validate_horizon(starts_at_s, ends_at_s, output_step_s) do
      {:ok,
       %{
         "starts_at_s" => starts_at_s,
         "ends_at_s" => ends_at_s,
         "output_step_s" => output_step_s
       }}
    end
  end

  defp normalize_coverage(_coverage), do: {:error, {:invalid_policy_input, :coverage}}

  defp validate_horizon(starts_at_s, ends_at_s, output_step_s) do
    duration_s = ends_at_s - starts_at_s

    cond do
      duration_s <= 0.0 ->
        {:error, {:invalid_horizon, :non_positive_duration}}

      duration_s > @duration_envelope.maximum ->
        {:error, {:unsupported_horizon, :maximum_24_hours}}

      output_step_s != @output_step_s ->
        {:error, {:unsupported_scheduler, output_step_s}}

      true ->
        :ok
    end
  end

  defp validate_total_mass(dry_mass_kg, propellant_mass_kg) do
    total = dry_mass_kg + propellant_mass_kg

    cond do
      total < @spacecraft_numeric_envelope.total_mass_kg.minimum ->
        {:error, {:invalid_policy_input, :total_mass_kg}}

      total > @spacecraft_numeric_envelope.total_mass_kg.maximum ->
        {:error, {:unsupported_policy_input, :total_mass_kg}}

      true ->
        :ok
    end
  end

  defp validate_asserted_total_mass(spacecraft, expected) do
    case optional_alias_value(spacecraft, ["total_mass_kg"]) do
      :missing -> :ok
      {:ok, value} when is_number(value) and value == expected -> :ok
      {:ok, _value} -> {:error, {:policy_drift, :total_mass_kg}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp validate_altitude([x, y, z]) do
    radius_km = Vector3.norm({x, y, z})
    altitude_km = radius_km - @central_body.equatorial_radius_km

    if altitude_km >= @initial_altitude_envelope.minimum and
         altitude_km <= @initial_altitude_envelope.maximum,
       do: :ok,
       else: {:error, {:unsupported_state, :initial_altitude_km}}
  end

  @doc false
  def validate_network_assertion(map) do
    case optional_alias_value(map, ["network_access"]) do
      :missing -> :ok
      {:ok, false} -> :ok
      {:ok, _value} -> {:error, :network_access_rejected}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc false
  def reject_campaign_provider(map) do
    case optional_alias_value(map, ["campaign_environment"]) do
      :missing -> :ok
      {:ok, nil} -> :ok
      {:ok, _value} -> {:error, :campaign_provider_rejected}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc false
  def policy_normalization_mode(%{} = input) do
    if serialized_policy_request?(input), do: :serialized, else: :public
  end

  def policy_normalization_mode(_input), do: :public

  @doc false
  def serialized_policy_request?(map) do
    Enum.any?(
      ["schema_contract", :schema_contract, "policy_fingerprint", :policy_fingerprint],
      &Map.has_key?(map, &1)
    )
  end

  @doc false
  def input_map(%_{} = value, _mode),
    do: {:error, {:unsupported_json_value, "$", {:struct, value.__struct__}}}

  def input_map(%{} = map, :serialized), do: JsonTerms.normalize_serialized_value(map, "$")
  def input_map(%{} = map, :public), do: JsonTerms.normalize_public_value(map, "$")
  def input_map(_input, _mode), do: {:error, {:invalid_policy_input, :execution_policy}}

  @doc false
  def reject_unknown_keys(map, allowed_keys, field) do
    allowed = MapSet.new(allowed_keys)

    unknown =
      map
      |> Map.keys()
      |> Enum.reject(&MapSet.member?(allowed, &1))
      |> Enum.uniq()
      |> Enum.sort()

    if unknown == [], do: :ok, else: {:error, {:unsupported_policy_fields, field, unknown}}
  end

  @doc false
  def alias_value(map, aliases, default, field) do
    present = Enum.filter(aliases, &Map.has_key?(map, &1))

    case present do
      [] when default == :required -> {:error, {:missing_policy_input, field}}
      [] -> {:ok, default}
      [key] -> {:ok, Map.get(map, key)}
      _keys -> {:error, {:duplicate_aliases, field}}
    end
  end

  @doc false
  def optional_alias_value(map, aliases) do
    case alias_value(map, aliases, :missing, List.first(aliases)) do
      {:ok, :missing} -> :missing
      {:ok, value} -> {:ok, value}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc false
  def has_alias?(map, aliases), do: optional_alias_value(map, aliases) != :missing

  defp stable_id(value, field) when is_binary(value) do
    if Orbital.Artifact.StableIdValidation.valid?(value),
      do: {:ok, value},
      else: {:error, {:invalid_stable_id, field}}
  end

  defp stable_id(_value, field), do: {:error, {:invalid_stable_id, field}}

  defp number(value, minimum, maximum, _field)
       when is_number(value) and value >= minimum and value <= maximum,
       do: {:ok, value * 1.0}

  defp number(value, _minimum, _maximum, field) when is_number(value),
    do: {:error, {:unsupported_numeric_input, field}}

  defp number(_value, _minimum, _maximum, field),
    do: {:error, {:invalid_numeric_input, field}}

  defp vector(values, maximum, field) when is_list(values) and length(values) == 3 do
    values
    |> Enum.reduce_while({:ok, []}, fn value, {:ok, acc} ->
      case number(value, -maximum, maximum, field) do
        {:ok, number} -> {:cont, {:ok, [number | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
      error -> error
    end
  end

  defp vector(_values, _maximum, field), do: {:error, {:invalid_vector, field}}

  @doc false
  def require_equal(value, value, _reason), do: :ok
  def require_equal(_value, _expected, reason), do: {:error, reason}

  @doc false
  def validate_projection(field, values, expected, normalizer) do
    normalized_expected = normalizer.(expected)

    normalized =
      values
      |> Enum.reject(&is_nil/1)
      |> Enum.map(normalizer)

    cond do
      is_nil(normalized_expected) ->
        {:error, {:invalid_identity_projection, field}}

      Enum.any?(normalized, &is_nil/1) ->
        {:error, {:invalid_identity_projection, field}}

      Enum.all?(normalized, &(&1 == normalized_expected)) ->
        :ok

      true ->
        {:error, {:conflicting_identity_projection, field}}
    end
  end
end
