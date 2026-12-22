defmodule Orbital.OrbitData.OmmMetadata do
  @moduledoc false

  @scale_labels Orbital.OrbitData.EvidenceSpec.supported_time_scales()

  alias Orbital.OrbitData.TleMetadata

  @supported_metadata_fields [
    "CCSDS_OMM_VERS",
    "CREATION_DATE",
    "ORIGINATOR",
    "OBJECT_NAME",
    "OBJECT_ID",
    "CENTER_NAME",
    "REF_FRAME",
    "TIME_SYSTEM",
    "MEAN_ELEMENT_THEORY",
    "EPOCH",
    "SEMI_MAJOR_AXIS",
    "INCLINATION",
    "RA_OF_ASC_NODE",
    "ECCENTRICITY",
    "ARG_OF_PERICENTER",
    "MEAN_ANOMALY",
    "MEAN_MOTION",
    "MEAN_MOTION_DOT",
    "MEAN_MOTION_DDOT",
    "BSTAR",
    "EPHEMERIS_TYPE",
    "CLASSIFICATION_TYPE",
    "NORAD_CAT_ID",
    "ELEMENT_SET_NO",
    "REV_AT_EPOCH"
  ]

  def supported_metadata_fields, do: @supported_metadata_fields

  def inspect(source, opts) when is_binary(source) do
    with {:ok, %{fields: fields, format: format, deviations: notes}} <-
           Orbital.OrbitData.Ccsds.read(source, Orbital.Ccsds.Omm, Keyword.take(opts, [:profile])),
         {:ok, metadata} <- metadata(fields, format, opts) do
      if notes == [] do
        {:ok, metadata}
      else
        {:ok, Map.put(metadata, "deviations", stringify_keys(notes))}
      end
    end
  end

  def inspect(_source, _opts), do: {:error, {:invalid_field, "ccsds_omm"}}

  defp metadata(fields, format, opts) do
    object_name = fields["OBJECT_NAME"]

    with {:ok, epoch} <- epoch(fields),
         {:ok, center_name} <- center_name(fields),
         {:ok, time_system} <- time_scale(fields),
         {:ok, mean_element_theory} <- required_value(fields, "MEAN_ELEMENT_THEORY"),
         {:ok, mean_motion_rev_per_day} <- Map.fetch(fields, "MEAN_MOTION"),
         {:ok, source} <-
           optional_map(
             Keyword.get(opts, :source, %{"format" => format}),
             "source"
           ),
         {:ok, provenance} <- optional_map(Keyword.get(opts, :provenance, %{}), "provenance") do
      regime = TleMetadata.mean_element_regime(mean_motion_rev_per_day, fields["ECCENTRICITY"])
      object_id = fields["OBJECT_ID"]

      provenance =
        provenance
        |> adapter_provenance(
          format,
          "orbit_data.inspect_ccsds_omm"
        )

      {:ok,
       %{
         "format" => format,
         "ccsds_omm_version" => fields["CCSDS_OMM_VERS"] || "2.0",
         "creation_date" => fields["CREATION_DATE"],
         "originator" => fields["ORIGINATOR"],
         "object_name" => object_name,
         "object_id" => object_id,
         "center_name" => center_name,
         "ref_frame" => fields["REF_FRAME"],
         "time_system" => time_system,
         "mean_element_theory" => mean_element_theory,
         "epoch" => epoch,
         "semi_major_axis_km" => regime["semi_major_axis_km"],
         "imported_semi_major_axis_km" => fields["SEMI_MAJOR_AXIS"],
         "inclination_deg" => fields["INCLINATION"],
         "raan_deg" => fields["RA_OF_ASC_NODE"],
         "eccentricity" => fields["ECCENTRICITY"],
         "argument_of_pericenter_deg" => fields["ARG_OF_PERICENTER"],
         "mean_anomaly_deg" => fields["MEAN_ANOMALY"],
         "mean_motion_rev_per_day" => mean_motion_rev_per_day,
         "mean_motion_rad_per_s" => regime["mean_motion_rad_per_s"],
         "mean_motion_first_derivative" => fields["MEAN_MOTION_DOT"],
         "mean_motion_second_derivative" => fields["MEAN_MOTION_DDOT"],
         "bstar" => fields["BSTAR"],
         "ephemeris_type" => fields["EPHEMERIS_TYPE"],
         "classification_type" => fields["CLASSIFICATION_TYPE"],
         "norad_catalog_id" => fields["NORAD_CAT_ID"] && to_string(fields["NORAD_CAT_ID"]),
         "element_set_number" => fields["ELEMENT_SET_NO"],
         "revolution_number_at_epoch" => fields["REV_AT_EPOCH"],
         "orbital_period_min" => regime["orbital_period_min"],
         "perigee_altitude_km" => regime["perigee_altitude_km"],
         "apogee_altitude_km" => regime["apogee_altitude_km"],
         "altitude_regime" => regime["altitude_regime"],
         "mean_element_analysis_status" => "preflight_estimate_not_cartesian_state",
         "accepted_planning_state_compatible" => false,
         "required_propagation_regime" => required_propagation_regime(mean_element_theory),
         "state_vector_status" => "not_generated",
         "known_limits" => [
           "omm_requires_declared_mean_element_theory_not_cartesian_handoff",
           "omm_mean_element_altitudes_are_preflight_estimates",
           "no_state_vector_generated"
         ],
         "source" => source,
         "provenance" => provenance
       }
       |> compact_map()}
    else
      :error -> {:error, {:missing_field, "MEAN_MOTION"}}
      error -> error
    end
  end

  defp epoch(fields) do
    with {:ok, epoch} <- Orbital.Ccsds.Epoch.to_epoch(fields["EPOCH"], fields["TIME_SYSTEM"]) do
      {:ok,
       Map.put(
         Orbital.Foundation.Epoch.to_map(epoch),
         "iso8601",
         Orbital.Ccsds.Epoch.format(epoch)
       )}
    end
  end

  defp center_name(fields) do
    case fields |> Map.get("CENTER_NAME", "EARTH") |> String.upcase() do
      "EARTH" -> {:ok, "EARTH"}
      _center -> {:error, {:unsupported_field, "CENTER_NAME"}}
    end
  end

  defp time_scale(fields) do
    case fields |> Map.get("TIME_SYSTEM", "UTC") |> String.downcase() do
      scale when scale in @scale_labels -> {:ok, scale}
      _scale -> {:error, {:invalid_field, "TIME_SYSTEM"}}
    end
  end

  defp required_propagation_regime(mean_element_theory) do
    theory = mean_element_theory |> to_string() |> String.trim() |> String.downcase()

    cond do
      theory in ["sgp", "sgp4", "sgp/sgp4", "sdp4", "sgp4-xp"] -> "sgp4"
      theory == "" -> "declared_mean_element_theory"
      true -> theory
    end
  end

  defp required_value(fields, key) do
    case Map.get(fields, key) do
      field_value when is_binary(field_value) and field_value != "" -> {:ok, field_value}
      _value -> {:error, {:missing_field, key}}
    end
  end

  defp optional_map(%{} = map, _path), do: {:ok, stringify_keys(map)}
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

  defp compact_map(map) do
    map
    |> Enum.reject(fn {_key, field_value} -> field_value in [nil, ""] end)
    |> Map.new()
  end

  defp stringify_keys(%{} = map) do
    Map.new(map, fn
      {key, field_value} when is_atom(key) -> {Atom.to_string(key), stringify_keys(field_value)}
      {key, field_value} when is_binary(key) -> {key, stringify_keys(field_value)}
      {key, field_value} -> {key, stringify_keys(field_value)}
    end)
  end

  defp stringify_keys(values) when is_list(values), do: Enum.map(values, &stringify_keys/1)
  defp stringify_keys(field_value) when is_boolean(field_value), do: field_value
  defp stringify_keys(nil), do: nil
  defp stringify_keys(field_value) when is_atom(field_value), do: Atom.to_string(field_value)
  defp stringify_keys(field_value), do: field_value
end
