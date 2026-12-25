defmodule Orbital.Ccsds.Odm.Fields do
  @moduledoc false
  alias Orbital.Ccsds.{Number, ParseError}

  @axis ~w(X Y Z X_DOT Y_DOT Z_DOT)
  @cov for {row, i} <- Enum.with_index(@axis),
           col <- Enum.take(@axis, i + 1),
           do: "C#{row}_#{col}"
  @header ~w(CLASSIFICATION CREATION_DATE ORIGINATOR MESSAGE_ID)
  @metadata ~w(OBJECT_NAME OBJECT_ID CENTER_NAME REF_FRAME REF_FRAME_EPOCH TIME_SYSTEM)
  @shared ~w(ECCENTRICITY INCLINATION RA_OF_ASC_NODE ARG_OF_PERICENTER)
  @groups %{
    header: @header,
    state: ["EPOCH" | @axis],
    accel: ~w(X_DDOT Y_DDOT Z_DDOT),
    keplerian: ["SEMI_MAJOR_AXIS"] ++ @shared ++ ~w(TRUE_ANOMALY MEAN_ANOMALY GM),
    mean: ~w(EPOCH SEMI_MAJOR_AXIS MEAN_MOTION) ++ @shared ++ ~w(MEAN_ANOMALY GM),
    spacecraft: ~w(MASS SOLAR_RAD_AREA SOLAR_RAD_COEFF DRAG_AREA DRAG_COEFF),
    tle:
      ~w(EPHEMERIS_TYPE CLASSIFICATION_TYPE NORAD_CAT_ID ELEMENT_SET_NO REV_AT_EPOCH BSTAR BTERM MEAN_MOTION_DOT MEAN_MOTION_DDOT AGOM),
    covariance: ["COV_REF_FRAME" | @cov],
    maneuver:
      ~w(MAN_EPOCH_IGNITION MAN_DURATION MAN_DELTA_MASS MAN_REF_FRAME MAN_DV_1 MAN_DV_2 MAN_DV_3)
  }
  @metadata_by_type %{
    opm: @metadata,
    omm: @metadata ++ ["MEAN_ELEMENT_THEORY"],
    oem:
      @metadata ++
        ~w(START_TIME USEABLE_START_TIME USEABLE_STOP_TIME STOP_TIME INTERPOLATION INTERPOLATION_DEGREE)
  }
  @blocks %{
    opm: [:header, :metadata, :state, :keplerian, :spacecraft, :covariance, :maneuver, :user],
    omm: [:header, :metadata, :mean, :spacecraft, :tle, :covariance, :user],
    oem: [:header, :metadata, :state, :covariance]
  }
  @epochs ~w(CREATION_DATE REF_FRAME_EPOCH START_TIME USEABLE_START_TIME USEABLE_STOP_TIME STOP_TIME EPOCH MAN_EPOCH_IGNITION)
  @integers ~w(NORAD_CAT_ID ELEMENT_SET_NO REV_AT_EPOCH EPHEMERIS_TYPE INTERPOLATION_DEGREE)
  @text @header ++
          @metadata ++
          @epochs ++
          ~w(INTERPOLATION MEAN_ELEMENT_THEORY COV_REF_FRAME MAN_REF_FRAME CLASSIFICATION_TYPE)
  @units for {unit, keys} <- [
               {"km", ~w(X Y Z SEMI_MAJOR_AXIS)},
               {"km/s", ~w(X_DOT Y_DOT Z_DOT MAN_DV_1 MAN_DV_2 MAN_DV_3)},
               {"km/s**2", ~w(X_DDOT Y_DDOT Z_DDOT)},
               {"deg",
                ~w(INCLINATION RA_OF_ASC_NODE ARG_OF_PERICENTER TRUE_ANOMALY MEAN_ANOMALY)},
               {"km**3/s**2", ["GM"]},
               {"kg", ~w(MASS MAN_DELTA_MASS)},
               {"s", ["MAN_DURATION"]},
               {"m**2", ~w(SOLAR_RAD_AREA DRAG_AREA)},
               {"rev/day", ["MEAN_MOTION"]},
               {"1/ER", ["BSTAR"]},
               {"m**2/kg", ~w(BTERM AGOM)},
               {"rev/day**2", ["MEAN_MOTION_DOT"]},
               {"rev/day**3", ["MEAN_MOTION_DDOT"]}
             ],
             key <- keys,
             into: %{},
             do: {key, unit}
  @cov_units Map.new(@cov, fn key ->
               {key,
                Enum.at(["km**2", "km**2/s", "km**2/s**2"], length(:binary.matches(key, "DOT")))}
             end)
  @all_units Map.merge(@units, @cov_units)

  def metadata_epochs(type, v, line, profile \\ :strict) do
    required = ~w(OBJECT_NAME OBJECT_ID CENTER_NAME REF_FRAME TIME_SYSTEM)

    keys =
      case type do
        :omm -> required ++ ["MEAN_ELEMENT_THEORY"]
        :opm -> required
        :oem -> required ++ ~w(START_TIME STOP_TIME)
      end

    keys =
      if profile == :gp_producer do
        for key <- ~w(OBJECT_NAME OBJECT_ID),
            not Map.has_key?(v, key),
            do: ParseError.fail(:missing_keyword, line, key)

        Enum.drop(keys, 2)
      else
        keys
      end

    Orbital.Ccsds.Ndm.Fields.require_fields(v, keys, line)

    for {key, text} <- v,
        epoch?(key),
        into: %{},
        do: {key, Orbital.Ccsds.Ndm.Fields.check_epoch(text, v["TIME_SYSTEM"], line, key)}
  end

  def blocks(type), do: Map.fetch!(@blocks, type)
  def keys(type, :metadata), do: Map.fetch!(@metadata_by_type, type)
  def keys(:oem, :state), do: @groups.state ++ @groups.accel
  def keys(:oem, :covariance), do: ["EPOCH" | @groups.covariance]
  def keys(_, group), do: Map.get(@groups, group, [])
  def unit(key), do: @all_units[key]
  def covariance_keys, do: @cov
  def epoch?(key), do: key in @epochs

  for {type, blocks} <- @blocks,
      block <- blocks,
      key <- if(block == :metadata, do: @metadata_by_type[type], else: @groups[block] || []) do
    def group(unquote(type), unquote(key)), do: unquote(block)
  end

  def group(:oem, key) when key in ~w(X_DDOT Y_DDOT Z_DDOT), do: :state
  def group(type, "USER_DEFINED_" <> name) when type in [:opm, :omm] and name != "", do: :user
  def group(_, _), do: nil

  for key <- Enum.uniq(@text), do: defp(kind(unquote(key)), do: :text)
  for key <- @integers, do: defp(kind(unquote(key)), do: :integer)
  defp kind(_), do: :real

  def value(key, text, unit, line, version, syntax \\ :strict) do
    if unit && unit != @all_units[key], do: ParseError.fail(:invalid_unit, line, key)
    if text == "", do: ParseError.fail(:empty_value, line, key)

    if version == "2.0" and
         (key in ~w(CLASSIFICATION MESSAGE_ID BTERM AGOM) or
            {key, text} == {"MEAN_ELEMENT_THEORY", "SGP4-XP"}),
       do: ParseError.fail(:unsupported_version, line, key)

    case kind(key) do
      :text ->
        :binary.copy(text)

      :integer ->
        case Integer.parse(text) do
          {n, ""} when n >= 0 -> n
          _ -> ParseError.fail(:invalid_number, line, key)
        end

      :real when syntax == :xml ->
        Number.xml(text, line, key)

      :real when syntax == :gp_producer ->
        case Number.leading_zero(text) do
          ^text -> Number.read(text, line, key)
          normalized -> {:leading_decimal_point, Number.read(normalized, line, key)}
        end

      :real ->
        Number.read(text, line, key)
    end
  end
end
