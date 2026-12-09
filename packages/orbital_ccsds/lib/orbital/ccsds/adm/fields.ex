defmodule Orbital.Ccsds.Adm.Fields do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, Number, ParseError}

  @common ~w(OBJECT_NAME OBJECT_ID CENTER_NAME)
  @times ~w(TIME_SYSTEM START_TIME USEABLE_START_TIME USEABLE_STOP_TIME STOP_TIME)
  @interpolation ~w(INTERPOLATION_METHOD INTERPOLATION_DEGREE)
  @spin ~w(SPIN_ALPHA SPIN_DELTA SPIN_ANGLE SPIN_ANGLE_VEL)
  @nutation ~w(NUTATION NUTATION_PER NUTATION_PHASE)
  @momentum ~w(MOMENTUM_ALPHA MOMENTUM_DELTA NUTATION_VEL)
  @angvel ~w(ANGVEL_X ANGVEL_Y ANGVEL_Z)
  @angles ~w(ANGLE_1 ANGLE_2 ANGLE_3)
  @quat ~w(Q1 Q2 Q3 QC)
  @shared_types ~w(QUATERNION QUATERNION/DERIVATIVE EULER_ANGLE SPIN SPIN/NUTATION)
  def header("1.0"), do: ~w(CREATION_DATE ORIGINATOR)
  def header("2.0"), do: ~w(CLASSIFICATION CREATION_DATE ORIGINATOR MESSAGE_ID)
  def metadata(:apm, _), do: @common ++ ["TIME_SYSTEM"]

  def metadata(:aem, "1.0"),
    do:
      @common ++
        ~w(REF_FRAME_A REF_FRAME_B ATTITUDE_DIR) ++
        @times ++ ~w(ATTITUDE_TYPE QUATERNION_TYPE EULER_ROT_SEQ RATE_FRAME) ++ @interpolation

  def metadata(:aem, "2.0"),
    do:
      @common ++
        ~w(REF_FRAME_A REF_FRAME_B) ++
        @times ++ ~w(ATTITUDE_TYPE EULER_ROT_SEQ ANGVEL_FRAME) ++ @interpolation

  def check_meta(:apm, _, m, line),
    do: Ndm.Fields.require_fields(m, ~w(OBJECT_NAME OBJECT_ID TIME_SYSTEM), line)

  def check_meta(:aem, v, m, line) do
    Ndm.Fields.require_fields(
      m,
      ~w(OBJECT_NAME OBJECT_ID TIME_SYSTEM REF_FRAME_A REF_FRAME_B START_TIME STOP_TIME ATTITUDE_TYPE),
      line
    )

    type = m["ATTITUDE_TYPE"]

    types =
      if v == "1.0",
        do: ~w(QUATERNION/RATE EULER_ANGLE/RATE),
        else: ~w(QUATERNION/ANGVEL EULER_ANGLE/ANGVEL EULER_ANGLE/DERIVATIVE SPIN/NUTATION_MOM)

    unless type in @shared_types or type in types,
      do: ParseError.fail(:invalid_value, line, "ATTITUDE_TYPE")

    if v == "1.0" do
      choice!(m, "ATTITUDE_DIR", ~w(A2B B2A), line)

      if String.starts_with?(type, "QUATERNION"),
        do: choice!(m, "QUATERNION_TYPE", ~w(FIRST LAST), line),
        else: absent!(m, "QUATERNION_TYPE", line)
    end

    if String.starts_with?(type, "EULER_ANGLE") or
         (type == "QUATERNION/RATE" and m["EULER_ROT_SEQ"]) do
      sequence!(m["EULER_ROT_SEQ"], v, line)
    else
      absent!(m, "EULER_ROT_SEQ", line)
    end

    if !String.ends_with?(type, "/ANGVEL"), do: absent!(m, "ANGVEL_FRAME", line)

    if m["RATE_FRAME"] do
      unless String.ends_with?(type, "/RATE"),
        do: ParseError.fail(:unexpected_keyword, line, "RATE_FRAME")

      choice!(m, "RATE_FRAME", ~w(REF_FRAME_A REF_FRAME_B), line)
    end

    if m["INTERPOLATION_METHOD"], do: Ndm.Fields.require_fields(m, ["INTERPOLATION_DEGREE"], line)

    if m["INTERPOLATION_DEGREE"] &&
         !match?({i, ""} when i > 0, Integer.parse(m["INTERPOLATION_DEGREE"])),
       do: ParseError.fail(:invalid_value, line, "INTERPOLATION_DEGREE")
  end

  defp absent!(m, key, line), do: if(m[key], do: ParseError.fail(:unexpected_keyword, line, key))

  def choice!(m, key, values, line) do
    Ndm.Fields.require_fields(m, [key], line)
    unless m[key] in values, do: ParseError.fail(:invalid_value, line, key)
  end

  def sequence!(value, v, line) do
    valid = if v == "1.0", do: ~c"123", else: ~c"XYZ"

    case value do
      <<x, y, z>> when x != y and y != z ->
        unless Enum.all?([x, y, z], &(&1 in valid)),
          do: ParseError.fail(:invalid_value, line, "EULER_ROT_SEQ")

      _ ->
        ParseError.fail(:invalid_value, line, "EULER_ROT_SEQ")
    end

    axes(value)
  end

  def axes(nil), do: []
  def axes(seq), do: for(<<c <- seq>>, do: if(c in ?1..?3, do: <<c - ?1 + ?X>>, else: <<c>>))
  def quaternion("FIRST"), do: ~w(QC Q1 Q2 Q3)
  def quaternion(_), do: @quat
  def dots(keys), do: Enum.map(keys, &(&1 <> "_DOT"))
  def angles, do: @angles
  def spin, do: @spin
  def nutation, do: @nutation
  def momentum, do: @momentum
  def angvel, do: @angvel

  def columns(m) do
    q = quaternion(m["QUATERNION_TYPE"])
    seq = axes(m["EULER_ROT_SEQ"])
    angles = if m["ATTITUDE_DIR"], do: Enum.map(seq, &(&1 <> "_ANGLE")), else: @angles
    rates = Enum.map(if(seq == [], do: ~w(X Y Z), else: seq), &(&1 <> "_RATE"))

    case m["ATTITUDE_TYPE"] do
      "QUATERNION" -> q
      "QUATERNION/DERIVATIVE" -> q ++ dots(q)
      "QUATERNION/RATE" -> q ++ rates
      "QUATERNION/ANGVEL" -> q ++ @angvel
      "EULER_ANGLE" -> angles
      "EULER_ANGLE/RATE" -> angles ++ rates
      "EULER_ANGLE/DERIVATIVE" -> angles ++ dots(@angles)
      "EULER_ANGLE/ANGVEL" -> angles ++ @angvel
      "SPIN" -> @spin
      "SPIN/NUTATION" -> @spin ++ @nutation
      "SPIN/NUTATION_MOM" -> @spin ++ @momentum
    end
  end

  @angle_keys @angles ++
                ~w(X_ANGLE Y_ANGLE Z_ANGLE SPIN_ALPHA SPIN_DELTA SPIN_ANGLE NUTATION NUTATION_PHASE MOMENTUM_ALPHA MOMENTUM_DELTA)
  @units [
    {"deg", @angle_keys},
    {"deg/s",
     @angvel ++
       ~w(X_RATE Y_RATE Z_RATE ANGLE_1_DOT ANGLE_2_DOT ANGLE_3_DOT SPIN_ANGLE_VEL NUTATION_VEL)},
    {"1/s", ~w(Q1_DOT Q2_DOT Q3_DOT QC_DOT)},
    {"kg*m**2", ~w(IXX IYY IZZ IXY IXZ IYZ I11 I22 I33 I12 I13 I23)},
    {"s", ~w(NUTATION_PER MAN_DURATION)},
    {"N*m", ~w(MAN_TOR_X MAN_TOR_Y MAN_TOR_Z MAN_TOR_1 MAN_TOR_2 MAN_TOR_3)},
    {"kg", ["MAN_DELTA_MASS"]}
  ]
  @unit_by_key for {unit, keys} <- @units, key <- keys, into: %{}, do: {key, unit}
  def unit(key), do: Map.get(@unit_by_key, key)

  def number(text, key, line), do: check_number!(Number.read(text, line, key), key, line)

  def check_number!(n, key, line) do
    if !is_number(n) or ((n < -360 or n >= 360) and unit(key) == "deg") or
         (key == "NUTATION_PER" and n <= 0),
       do: ParseError.fail(:invalid_value, line, key)

    n
  end

  def epoch(text, scale, line, key) do
    relative =
      case {scale, text} do
        {clock, "0000-" <> elapsed} when clock in ["MET", "MRT"] -> elapsed
        _ -> text
      end

    Ndm.Fields.check_epoch(relative, scale, line, key)
  end

  # Cross-scale comparisons are rare. Convert the exact decimal boundary to integer ticks.
  def tai_key(scale, {whole, normal_second, fraction}, line) do
    offset_ms =
      case scale do
        "TAI" ->
          0

        "GPS" ->
          19_000

        "TT" ->
          -32_184

        "UTC" ->
          instant = if normal_second, do: whole, else: whole - 1

          case Orbital.Foundation.LeapSeconds.tai_minus_utc(instant) do
            n when is_integer(n) ->
              if Orbital.Foundation.LeapSeconds.beyond_table?(instant),
                do: ParseError.fail(:incomparable_time_system, line, "TIME_SYSTEM")

              n * 1000

            _ ->
              ParseError.fail(:incomparable_time_system, line, "TIME_SYSTEM")
          end

        _ ->
          ParseError.fail(:incomparable_time_system, line, "TIME_SYSTEM")
      end

    places = max(byte_size(fraction), 3)
    base = Integer.pow(10, places)

    ticks =
      (whole * 1000 + offset_ms) * div(base, 1000) +
        String.to_integer(String.pad_trailing(fraction, places, "0"))

    seconds = Integer.floor_div(ticks, base)

    remainder =
      Integer.mod(ticks, base)
      |> Integer.to_string()
      |> String.pad_leading(places, "0")
      |> String.trim_trailing("0")

    {seconds, remainder}
  end

  def ordered!(keys, previous, key, line) do
    case Enum.find_index(keys, &(&1 == key)) do
      nil -> ParseError.fail(:unknown_keyword, line, key)
      index when index <= previous -> ParseError.fail(:unexpected_keyword, line, key)
      index -> index
    end
  end
end
