defmodule Orbital.Ccsds.Tdm.Fields do
  @moduledoc false
  alias Orbital.Ccsds.{Number, ParseError}
  @header ~w(CREATION_DATE ORIGINATOR MESSAGE_ID)
  @meta ~w(TRACK_ID DATA_TYPES TIME_SYSTEM START_TIME STOP_TIME PARTICIPANT_n MODE PATH PATH_1 PATH_2 EPHEMERIS_NAME_n TRANSMIT_BAND RECEIVE_BAND TURNAROUND_NUMERATOR TURNAROUND_DENOMINATOR TIMETAG_REF INTEGRATION_INTERVAL INTEGRATION_REF FREQ_OFFSET RANGE_MODE RANGE_MODULUS RANGE_UNITS ANGLE_TYPE REFERENCE_FRAME INTERPOLATION INTERPOLATION_DEGREE DOPPLER_COUNT_BIAS DOPPLER_COUNT_SCALE DOPPLER_COUNT_ROLLOVER TRANSMIT_DELAY_n RECEIVE_DELAY_n DATA_QUALITY CORRECTION_ANGLE_1 CORRECTION_ANGLE_2 CORRECTION_DOPPLER CORRECTION_MAG CORRECTION_RANGE CORRECTION_RCS CORRECTION_RECEIVE CORRECTION_TRANSMIT CORRECTION_ABERRATION_YEARLY CORRECTION_ABERRATION_DIURNAL CORRECTIONS_APPLIED)
  @obs ~w(ANGLE_1 ANGLE_2 CARRIER_POWER CLOCK_BIAS CLOCK_DRIFT DOPPLER_COUNT DOPPLER_INSTANTANEOUS DOPPLER_INTEGRATED DOR MAG PC_N0 PR_N0 PRESSURE RANGE RCS RECEIVE_FREQ RECEIVE_FREQ_n RECEIVE_PHASE_CT_n RHUMIDITY STEC TEMPERATURE TRANSMIT_FREQ_n TRANSMIT_FREQ_RATE_n TRANSMIT_PHASE_CT_n TROPO_DRY TROPO_WET VLBI_DELAY)
  @enums %{
    "MODE" => ~w(SEQUENTIAL SINGLE_DIFF),
    "TIMETAG_REF" => ~w(TRANSMIT RECEIVE),
    "INTEGRATION_REF" => ~w(START MIDDLE END),
    "RANGE_MODE" => ~w(COHERENT CONSTANT ONE_WAY),
    "RANGE_UNITS" => ~w(KM RU S),
    "ANGLE_TYPE" => ~w(AZEL RADEC XEYN XSYE),
    "DOPPLER_COUNT_ROLLOVER" => ~w(YES NO),
    "DATA_QUALITY" => ~w(RAW VALIDATED DEGRADED),
    "CORRECTIONS_APPLIED" => ~w(YES NO)
  }
  expand = fn keys ->
    Enum.flat_map(keys, fn key ->
      if String.ends_with?(key, "_n"),
        do: Enum.map(1..5, &String.replace_suffix(key, "n", Integer.to_string(&1))),
        else: [key]
    end)
  end

  @metadata expand.(@meta)
  @observations expand.(@obs)
  @v2 expand.(
        ~w(MESSAGE_ID TRACK_ID DATA_TYPES EPHEMERIS_NAME_n INTERPOLATION INTERPOLATION_DEGREE DOPPLER_COUNT_BIAS DOPPLER_COUNT_SCALE DOPPLER_COUNT_ROLLOVER CORRECTION_MAG CORRECTION_RCS CORRECTION_ABERRATION_YEARLY CORRECTION_ABERRATION_DIURNAL DOPPLER_COUNT TRANSMIT_PHASE_CT_n RECEIVE_PHASE_CT_n MAG RCS)
      )
  @observation_table Map.new(@observations, &{&1, &1})
  @ints ~w(TURNAROUND_NUMERATOR TURNAROUND_DENOMINATOR INTERPOLATION_DEGREE DOPPLER_COUNT_SCALE)
  @numeric expand.(
             ~w(INTEGRATION_INTERVAL FREQ_OFFSET RANGE_MODULUS DOPPLER_COUNT_BIAS TRANSMIT_DELAY_n RECEIVE_DELAY_n)
           ) ++ Enum.filter(@metadata, &String.starts_with?(&1, "CORRECTION_"))
  @phase expand.(~w(RECEIVE_PHASE_CT_n TRANSMIT_PHASE_CT_n))
  @positive expand.(
              ~w(TRANSMIT_FREQ_n INTEGRATION_INTERVAL DOPPLER_COUNT_BIAS DOPPLER_COUNT_SCALE INTERPOLATION_DEGREE)
            )
  @nonnegative expand.(
                 ~w(TEMPERATURE RANGE_MODULUS TRANSMIT_DELAY_n RECEIVE_DELAY_n TROPO_DRY TROPO_WET)
               )
  @phase_table Map.from_keys(@phase, true)
  @positive_table Map.from_keys(@positive, true)
  @nonnegative_table Map.from_keys(@nonnegative, true)
  @indices for prefix <-
                 ~w(RECEIVE_FREQ TRANSMIT_FREQ TRANSMIT_FREQ_RATE RECEIVE_PHASE_CT TRANSMIT_PHASE_CT EPHEMERIS_NAME TRANSMIT_DELAY RECEIVE_DELAY),
               i <- 1..5,
               into: %{},
               do: {prefix <> "_" <> Integer.to_string(i), i}
  def index(key), do: @indices[key]
  def metadata, do: @metadata
  def header, do: @header
  def observations, do: @observations
  def canonical(key), do: Map.get(@observation_table, key)

  def version!(key, "1.0", line) when key in @v2,
    do: ParseError.fail(:unsupported_version, line, key)

  def version!(_, _, _), do: :ok

  def read(key, value, line, _)
      when is_map_key(@observation_table, key) and not is_map_key(@phase_table, key) and
             key != "DOPPLER_COUNT" do
    domain(key, Number.read(value, line, key), line)
  end

  def read(key, value, line, format) do
    value =
      cond do
        key in @ints or (key == "DOPPLER_COUNT" and format == :kvn) ->
          integer(key, value, line)

        key == "DOPPLER_COUNT" ->
          decimal_integer(key, value, line)

        key in @numeric ->
          Number.read(value, line, key)

        true ->
          value
      end

    validate(key, value, line)
  end

  defp integer(key, value, line) do
    case Integer.parse(value) do
      {i, ""} -> i
      _ -> ParseError.fail(:invalid_number, line, key)
    end
  end

  defp decimal_integer(key, value, line) do
    case Integer.parse(value) do
      {n, ""} ->
        n

      _ ->
        case Regex.run(~r/\A([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?\z/, value,
               capture: :all_but_first
             ) do
          nil ->
            ParseError.fail(:invalid_number, line, key)

          parts ->
            [sign, whole, fraction, exponent] = Enum.take(parts ++ ["", "", ""], 4)
            digits = whole <> fraction

            if digits == "", do: ParseError.fail(:invalid_number, line, key)

            shift =
              if(exponent == "", do: 0, else: String.to_integer(exponent)) - byte_size(fraction)

            trimmed = String.trim_trailing(digits, "0")

            cond do
              trimmed == "" ->
                0

              shift > 308 ->
                ParseError.fail(:invalid_number, line, key)

              shift >= 0 ->
                String.to_integer(sign <> digits) * Integer.pow(10, shift)

              byte_size(digits) + shift >= byte_size(trimmed) ->
                String.to_integer(sign <> binary_part(digits, 0, byte_size(digits) + shift))

              true ->
                ParseError.fail(:invalid_number, line, key)
            end
        end
    end
  end

  def validate(key, value, line) do
    valid =
      cond do
        is_map_key(@phase_table, key) ->
          is_binary(value) and Regex.match?(~r/\A[+-]?\d+(?:\.\d+)?\z/, value)

        key in @ints or key == "DOPPLER_COUNT" ->
          is_integer(value)

        is_map_key(@observation_table, key) or key in @numeric ->
          is_number(value)

        true ->
          is_binary(value) and value != "" and String.trim(value) == value and
            :binary.match(value, ["\r", "\n"]) == :nomatch
      end

    unless valid, do: ParseError.fail(:invalid_value, line, key)

    domain(key, value, line)
  end

  defp domain(key, value, line) do
    valid =
      cond do
        is_map_key(@positive_table, key) ->
          value > 0

        is_map_key(@nonnegative_table, key) ->
          value >= 0

        key in ~w(ANGLE_1 ANGLE_2) ->
          value >= -180 and value < 360

        key == "RHUMIDITY" ->
          value >= 0 and value <= 100

        key in ~w(TURNAROUND_NUMERATOR TURNAROUND_DENOMINATOR) ->
          value in -2_147_483_648..2_147_483_647

        is_map_key(@enums, key) ->
          String.upcase(value) in @enums[key]

        true ->
          true
      end

    unless valid, do: ParseError.fail(:invalid_value, line, key)
    value
  end
end
