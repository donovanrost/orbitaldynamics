defmodule Orbital.Ccsds.Tdm.Segment do
  @moduledoc "A tracking pass in native units. Observations are ordered {keyword, epoch text, value} triples."
  defstruct metadata: %{}, comments: %{}, observations: []
end

defmodule Orbital.Ccsds.Tdm.Tracking do
  @moduledoc "Measurement configuration with TDM defaults applied. Paths retain participant indices."
  defstruct [
    :participants,
    :mode,
    :path,
    :path_1,
    :path_2,
    :path_type,
    :time_system,
    :timetag_ref,
    :integration_ref,
    :integration_interval,
    :freq_offset,
    :range_mode,
    :range_modulus,
    :range_units,
    :turnaround_numerator,
    :turnaround_denominator,
    :doppler_count_bias,
    :doppler_count_scale,
    :doppler_count_rollover,
    :angle_type,
    :reference_frame,
    :interpolation,
    :interpolation_degree,
    :data_quality,
    :corrections,
    :corrections_applied,
    :ephemeris_names,
    :transmit_delays,
    :receive_delays,
    :transmit_band,
    :receive_band
  ]

  def from_metadata(metadata) do
    participants = indexed(metadata, "PARTICIPANT")
    path = path(metadata["PATH"])

    %__MODULE__{
      participants: participants,
      mode: enum(metadata["MODE"]),
      path: path,
      path_1: path(metadata["PATH_1"]),
      path_2: path(metadata["PATH_2"]),
      path_type: classify(path),
      time_system: String.upcase(metadata["TIME_SYSTEM"]),
      timetag_ref: enum(metadata["TIMETAG_REF"]),
      integration_ref: enum(metadata["INTEGRATION_REF"]),
      integration_interval: metadata["INTEGRATION_INTERVAL"],
      freq_offset: metadata["FREQ_OFFSET"] || 0.0,
      range_mode: enum(metadata["RANGE_MODE"]),
      range_modulus: metadata["RANGE_MODULUS"] || 0.0,
      range_units: enum(metadata["RANGE_UNITS"] || "km"),
      turnaround_numerator: metadata["TURNAROUND_NUMERATOR"],
      turnaround_denominator: metadata["TURNAROUND_DENOMINATOR"],
      doppler_count_bias: metadata["DOPPLER_COUNT_BIAS"],
      doppler_count_scale: metadata["DOPPLER_COUNT_SCALE"] || 1,
      doppler_count_rollover: flag(metadata["DOPPLER_COUNT_ROLLOVER"]),
      angle_type: enum(metadata["ANGLE_TYPE"]),
      reference_frame: metadata["REFERENCE_FRAME"],
      interpolation: metadata["INTERPOLATION"],
      interpolation_degree: metadata["INTERPOLATION_DEGREE"],
      data_quality: enum(metadata["DATA_QUALITY"] || "RAW"),
      corrections:
        Map.filter(metadata, fn {key, _} -> String.starts_with?(key, "CORRECTION_") end),
      corrections_applied: flag(metadata["CORRECTIONS_APPLIED"]),
      ephemeris_names: indexed(metadata, "EPHEMERIS_NAME"),
      transmit_delays: delays(metadata, participants, "TRANSMIT_DELAY"),
      receive_delays: delays(metadata, participants, "RECEIVE_DELAY"),
      transmit_band: metadata["TRANSMIT_BAND"],
      receive_band: metadata["RECEIVE_BAND"]
    }
  end

  defp indexed(metadata, key),
    do: for(i <- 1..5, value = metadata["#{key}_#{i}"], into: %{}, do: {i, value})

  defp delays(metadata, participants, key),
    do: Map.new(participants, fn {i, _} -> {i, metadata["#{key}_#{i}"] || 0.0} end)

  defp path(nil), do: nil
  defp path(value), do: value |> String.split(",") |> Enum.map(&String.to_integer/1)
  defp classify(nil), do: nil
  defp classify([_, _]), do: :one_way
  defp classify([a, _, a]), do: :two_way
  defp classify([_, _, _]), do: :three_way
  defp classify(_), do: :n_way
  defp flag(nil), do: nil
  defp flag(value), do: String.upcase(value) == "YES"

  for value <-
        ~w(sequential single_diff transmit receive start middle end coherent constant one_way km ru s azel radec xeyn xsye raw validated degraded)a do
    defp normalized(unquote(value |> Atom.to_string() |> String.upcase())), do: unquote(value)
  end

  defp enum(nil), do: nil
  defp enum(value), do: normalized(String.upcase(value))
end
