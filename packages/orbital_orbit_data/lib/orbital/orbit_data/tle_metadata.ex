defmodule Orbital.OrbitData.TleMetadata do
  @moduledoc false

  @earth_mu_km3_s2 398_600.4418
  @earth_equatorial_radius_km 6_378.137
  @supported_metadata_fields [
    "OBJECT_NAME",
    "SATELLITE_CATALOG_NUMBER",
    "CLASSIFICATION",
    "INTERNATIONAL_DESIGNATOR",
    "EPOCH",
    "INCLINATION",
    "RAAN",
    "ECCENTRICITY",
    "ARGUMENT_OF_PERIGEE",
    "MEAN_ANOMALY",
    "MEAN_MOTION",
    "MEAN_MOTION_FIRST_DERIVATIVE",
    "MEAN_MOTION_SECOND_DERIVATIVE",
    "BSTAR",
    "EPHEMERIS_TYPE",
    "ELEMENT_SET_NUMBER",
    "REVOLUTION_NUMBER_AT_EPOCH",
    "ORBITAL_PERIOD",
    "SEMI_MAJOR_AXIS",
    "PERIGEE_ALTITUDE",
    "APOGEE_ALTITUDE",
    "ALTITUDE_REGIME"
  ]

  def supported_metadata_fields, do: @supported_metadata_fields

  alias Orbital.OrbitData.Tle

  def inspect_tle(source, opts) when is_binary(source) or is_list(source) do
    with {:ok, record} <- Tle.decode(source),
         {:ok, source} <-
           optional_map(
             Keyword.get(opts, :source, %{"format" => "tle_two_line_element"}),
             "source"
           ),
         {:ok, provenance} <- optional_map(Keyword.get(opts, :provenance, %{}), "provenance") do
      elements = record.elements
      satellite_catalog_number = record.line1 |> binary_part(2, 5) |> String.trim()
      <<yy::binary-size(2), day::binary>> = record.epoch_token
      yy = yy |> String.trim_leading() |> String.to_integer()

      epoch = %{
        "year" => if(yy >= 57, do: 1900 + yy, else: 2000 + yy),
        "day_of_year" => day |> String.trim_leading() |> String.to_float(),
        "iso8601" => Orbital.Ccsds.Epoch.format(elements.epoch)
      }

      regime = mean_element_regime(elements.mean_motion_rev_per_day, elements.eccentricity)

      provenance =
        provenance
        |> adapter_provenance(
          "tle_two_line_element",
          "orbit_data.inspect_tle"
        )

      {:ok,
       %{
         "format" => "tle_two_line_element",
         "object_name" => elements.object_name || satellite_catalog_number,
         "satellite_catalog_number" => satellite_catalog_number,
         "classification" => elements.classification,
         "international_designator" => record.line1 |> binary_part(9, 8) |> String.trim(),
         "epoch" => epoch,
         "mean_motion_first_derivative" => elements.mean_motion_dot_over_2,
         "mean_motion_second_derivative" => elements.mean_motion_ddot_over_6,
         "bstar" => elements.bstar,
         "ephemeris_type" => elements.ephemeris_type,
         "element_set_number" => elements.element_set_number,
         "inclination_deg" => elements.inclination_deg,
         "raan_deg" => elements.raan_deg,
         "eccentricity" => elements.eccentricity,
         "argument_of_perigee_deg" => elements.argument_of_perigee_deg,
         "mean_anomaly_deg" => elements.mean_anomaly_deg,
         "mean_motion_rev_per_day" => elements.mean_motion_rev_per_day,
         "mean_motion_rad_per_s" => regime["mean_motion_rad_per_s"],
         "orbital_period_min" => regime["orbital_period_min"],
         "semi_major_axis_km" => regime["semi_major_axis_km"],
         "perigee_altitude_km" => regime["perigee_altitude_km"],
         "apogee_altitude_km" => regime["apogee_altitude_km"],
         "altitude_regime" => regime["altitude_regime"],
         "mean_element_analysis_status" => "preflight_estimate_not_sgp4_state",
         "revolution_number_at_epoch" => elements.revolution_number,
         "accepted_planning_state_compatible" => false,
         "required_propagation_regime" => "sgp4",
         "state_vector_status" => "not_generated",
         "known_limits" => [
           "tle_requires_sgp4_not_two_body_cartesian_handoff",
           "tle_mean_element_altitudes_are_preflight_estimates",
           "no_state_vector_generated"
         ],
         "source" => source,
         "provenance" => provenance
       }}
    else
      {:error, %Tle.ParseError{reason: :multiple_objects}} ->
        {:error, {:unsupported_field, "tle.multiple_objects"}}

      {:error, %Tle.ParseError{field: field}} ->
        {:error, {:invalid_field, legacy_field(field)}}

      error ->
        error
    end
  end

  def inspect_tle(_, _), do: {:error, {:invalid_field, "tle"}}

  defp legacy_field(:catalog_number), do: "tle.satellite_catalog_number"
  defp legacy_field(:mean_motion_dot_over_2), do: "tle.mean_motion_first_derivative"
  defp legacy_field(:mean_motion_ddot_over_6), do: "tle.mean_motion_second_derivative"
  defp legacy_field(:revolution_number), do: "tle.revolution_number_at_epoch"
  defp legacy_field(:record), do: "tle"
  defp legacy_field(field), do: "tle." <> Atom.to_string(field)

  def mean_element_regime(mean_motion_rev_per_day, eccentricity)
      when is_number(mean_motion_rev_per_day) and mean_motion_rev_per_day > 0.0 and
             is_number(eccentricity) do
    mean_motion_rad_per_s = mean_motion_rev_per_day * 2.0 * :math.pi() / 86_400.0
    semi_major_axis_km = :math.pow(@earth_mu_km3_s2 / :math.pow(mean_motion_rad_per_s, 2), 1 / 3)
    perigee_altitude_km = semi_major_axis_km * (1.0 - eccentricity) - @earth_equatorial_radius_km
    apogee_altitude_km = semi_major_axis_km * (1.0 + eccentricity) - @earth_equatorial_radius_km

    %{
      "mean_motion_rad_per_s" => mean_motion_rad_per_s,
      "orbital_period_min" => 1_440.0 / mean_motion_rev_per_day,
      "semi_major_axis_km" => semi_major_axis_km,
      "perigee_altitude_km" => perigee_altitude_km,
      "apogee_altitude_km" => apogee_altitude_km,
      "altitude_regime" => altitude_regime(perigee_altitude_km, apogee_altitude_km)
    }
  end

  defp altitude_regime(perigee_altitude_km, apogee_altitude_km) do
    cond do
      perigee_altitude_km < 160.0 ->
        "decay_or_reentry_screening"

      apogee_altitude_km < 2_000.0 ->
        "leo"

      perigee_altitude_km >= 34_000.0 and apogee_altitude_km <= 38_000.0 ->
        "geo"

      apogee_altitude_km >= 35_786.0 ->
        "heo_or_transfer"

      true ->
        "meo"
    end
  end

  defp optional_map(%{} = value, _path), do: {:ok, stringify_keys(value)}
  defp optional_map(nil, _path), do: {:ok, %{}}
  defp optional_map(_value, path), do: {:error, {:invalid_field, path}}

  defp adapter_provenance(provenance, input_format, import_adapter) do
    provenance
    |> Kernel.||(%{})
    |> stringify_keys()
    |> Map.put_new("input_format", input_format)
    |> Map.put_new("import_adapter", import_adapter)
    |> Map.put_new("trust_boundary", "external_orbit_data_adapter")
    |> Map.put_new("network_access", false)
  end

  defp stringify_keys(%{} = map) do
    Map.new(map, fn {key, value} ->
      key = if is_atom(key), do: Atom.to_string(key), else: key
      {key, stringify_keys(value)}
    end)
  end

  defp stringify_keys(values) when is_list(values), do: Enum.map(values, &stringify_keys/1)
  defp stringify_keys(value) when is_boolean(value), do: value
  defp stringify_keys(nil), do: nil
  defp stringify_keys(value) when is_atom(value), do: Atom.to_string(value)
  defp stringify_keys(value), do: value
end
