defmodule Orbital.Ccsds.Acm.Fields do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, ParseError}
  alias Orbital.Ccsds.Ndm.Comprehensive.Layout

  @sections [
    metadata: "meta",
    attitude: "att",
    physical: "phys",
    covariance: "cov",
    maneuver: "man",
    determination: "ad",
    user_defined: "user"
  ]
  @rank @sections |> Keyword.keys() |> Enum.with_index() |> Map.new()
  @config %{
    type: :acm,
    version: "2.0",
    id: "CCSDS_ACM_VERS",
    elements: "ACM_DATA_ELEMENTS",
    model: Orbital.Ccsds.Acm,
    sections: @sections,
    ranks: @rank,
    labels: Map.new(@sections, fn {k, v} -> {k, String.upcase(v)} end),
    basis_keys: ~w(ATT_BASIS COV_BASIS),
    lines: %{"att" => "attLine", "cov" => "covLine"},
    list_histories: [],
    children: %{
      determination: %{kind: :sensor, kvn: "sensor", xml: "sensorData", sequence: "SENSOR_NUMBER"}
    },
    histories: [:attitude, :covariance],
    lists: %{attitude: :attitudes, covariance: :covariances, maneuver: :maneuvers},
    ordered: true,
    fields: __MODULE__,
    layout: __MODULE__
  }
  def config, do: @config

  @widths %{
    "QUATERNION" => 4,
    "EULER_ANGLES" => 3,
    "DCM" => 9,
    "ANGVEL" => 3,
    "Q_DOT" => 4,
    "EULER_RATE" => 3,
    "GYRO_BIAS" => 3,
    "NONE" => 0
  }
  @covariances ~w(ANGLE ANGLE_GYROBIAS ANGLE_ANGVEL QUATERNION QUATERNION_GYROBIAS QUATERNION_ANGVEL)
  @rates ~w(ANGVEL Q_DOT EULER_RATE GYRO_BIAS)
  @sequences ~w(XYX XYZ XZX XZY YXY YXZ YZX YZY ZXY ZXZ ZYX ZYZ)
  @methods ~w(EKF TRIAD QUEST BATCH Q_METHOD FILTER_SMOOTHER OTHER)
  @bases ~w(PREDICTED DETERMINED_GND DETERMINED_OBC SIMULATED)
  @attitudes ~w(QUATERNION EULER_ANGLES DCM) ++ @rates
  # Tables 5-2 through 5-8. XML enumerations allow either case except rotseqType.
  @tables %{
    header: [
      {"CLASSIFICATION", :text, nil, :optional},
      {"CREATION_DATE", :epoch, nil, :required},
      {"ORIGINATOR", :text, nil, :required},
      {"MESSAGE_ID", :text, nil, :optional}
    ],
    metadata: [
      {"CLASSIFICATION", :text, nil, :optional},
      {"OBJECT_NAME", :text, nil, :required},
      {"INTERNATIONAL_DESIGNATOR", :text, nil, :optional},
      {"CATALOG_NAME", :text, nil, :optional},
      {"OBJECT_DESIGNATOR", :text, nil, :optional},
      {"ORIGINATOR_POC", :text, nil, :optional},
      {"ORIGINATOR_POSITION", :text, nil, :optional},
      {"ORIGINATOR_PHONE", :text, nil, :optional},
      {"ORIGINATOR_EMAIL", :text, nil, :optional},
      {"ORIGINATOR_ADDRESS", :text, nil, :optional},
      {"ODM_MSG_LINK", :text, nil, :optional},
      {"CENTER_NAME", :text, nil, :optional},
      {"TIME_SYSTEM", :text, nil, :required},
      {"EPOCH_TZERO", :epoch, nil, :required},
      {"ACM_DATA_ELEMENTS", :text, nil, :optional},
      {"START_TIME", :tag, nil, :optional},
      {"STOP_TIME", :tag, nil, :optional},
      {"TAIMUTC_AT_TZERO", :real, "s", :optional},
      {"NEXT_LEAP_EPOCH", :epoch, nil, :optional},
      {"NEXT_LEAP_TAIMUTC", :real, "s", :optional}
    ],
    attitude: [
      {"ATT_ID", :text, nil, :optional},
      {"ATT_PREV_ID", :text, nil, :optional},
      {"ATT_BASIS", @bases ++ Enum.map(@bases, &String.downcase/1), nil, :optional},
      {"ATT_BASIS_ID", :text, nil, :optional},
      {"REF_FRAME_A", :text, nil, :required},
      {"REF_FRAME_B", :text, nil, :required},
      {"NUMBER_STATES", :positive_integer, nil, :required},
      {"ATT_TYPE", @attitudes ++ Enum.map(@attitudes, &String.downcase/1), nil, :required},
      {"EULER_ROT_SEQ", @sequences, nil, :optional},
      {"RATE_TYPE", @rates ++ Enum.map(@rates, &String.downcase/1) ++ ["NONE"], nil, :optional}
    ],
    physical: [
      {"DRAG_COEFF", :real, nil, :optional},
      {"WET_MASS", :nonnegative, "kg", :optional},
      {"DRY_MASS", :nonnegative, "kg", :optional},
      {"CP_REF_FRAME", :text, nil, :optional},
      {"CP", :vector, "m", :optional},
      {"INERTIA_REF_FRAME", :text, nil, :optional},
      {"IXX", :real, "kg*m**2", :optional},
      {"IYY", :real, "kg*m**2", :optional},
      {"IZZ", :real, "kg*m**2", :optional},
      {"IXY", :real, "kg*m**2", :optional},
      {"IXZ", :real, "kg*m**2", :optional},
      {"IYZ", :real, "kg*m**2", :optional}
    ],
    covariance: [
      {"COV_ID", :text, nil, :optional},
      {"COV_PREV_ID", :text, nil, :optional},
      {"COV_BASIS", @bases ++ Enum.map(@bases, &String.downcase/1), nil, :optional},
      {"COV_BASIS_ID", :text, nil, :optional},
      {"COV_REF_FRAME", :text, nil, :optional},
      {"COV_TYPE", @covariances ++ Enum.map(@covariances, &String.downcase/1), nil, :required}
    ],
    maneuver: [
      {"MAN_ID", :text, nil, :optional},
      {"MAN_PREV_ID", :text, nil, :optional},
      {"MAN_PURPOSE", :text, nil, :required},
      {"MAN_BEGIN_TIME", :real, "s", :required},
      {"MAN_END_TIME", :real, "s", :optional},
      {"MAN_DURATION", :nonnegative, "s", :optional},
      {"ACTUATOR_USED", :text, nil, :optional},
      {"TARGET_MOMENTUM", :vector, "N*m*s", :optional},
      {"TARGET_MOM_FRAME", :text, nil, :optional},
      {"TARGET_ATTITUDE", :quaternion, nil, :optional},
      {"TARGET_SPINRATE", :real, "deg/s", :optional}
    ],
    determination: [
      {"AD_ID", :text, nil, :optional},
      {"AD_PREV_ID", :text, nil, :optional},
      {"AD_METHOD", @methods ++ Enum.map(@methods, &String.downcase/1), nil, :optional},
      {"ATTITUDE_SOURCE", :text, nil, :optional},
      {"NUMBER_STATES", :positive_integer, nil, :optional},
      {"ATTITUDE_STATES", @attitudes ++ Enum.map(@attitudes, &String.downcase/1), nil, :required},
      {"EULER_ROT_SEQ", @sequences, nil, :optional},
      {"COV_TYPE", @covariances ++ Enum.map(@covariances, &String.downcase/1) ++ ["NONE"], nil,
       :optional},
      {"REF_FRAME_A", :text, nil, :required},
      {"REF_FRAME_B", :text, nil, :required},
      {"RATE_STATES", @rates ++ Enum.map(@rates, &String.downcase/1) ++ ["NONE"], nil, :optional},
      {"SIGMA_U", :real, "deg/s**1.5", :optional},
      {"SIGMA_V", :real, "deg/s**0.5", :optional},
      {"RATE_PROCESS_NOISE_STDDEV", :real, "deg/s**1.5", :optional}
    ],
    sensor: [
      {"SENSOR_NUMBER", :positive_integer, nil, :required},
      {"SENSOR_USED", :text, nil, :optional},
      {"NUMBER_SENSOR_NOISE_COVARIANCE", :positive_integer, nil, :optional},
      {"SENSOR_NOISE_STDDEV", :array, "deg", :optional},
      {"SENSOR_FREQUENCY", :positive, "Hz", :optional}
    ],
    user_defined: []
  }
  def table(kind), do: Map.fetch!(@tables, kind)

  def spec(kind, key, n) do
    case List.keyfind(table(kind), key, 0) do
      nil -> ParseError.fail(:unknown_keyword, n, key)
      {_, type, unit, _} -> {type, unit}
    end
  end

  def defaults(kind, f, n), do: Ndm.Comprehensive.Fields.defaults(table(kind), f, n)
  def opening(_, _, _), do: :ok
  def complete(_, _), do: :ok

  def new(:attitude, f, _, _), do: {"attLine", f["NUMBER_STATES"], nil}
  def new(:covariance, f, _, _), do: {"covLine", length(units(f["COV_TYPE"])), nil}

  def units(type) do
    {base, tail} =
      case String.upcase(type) do
        "ANGLE" <> tail -> {List.duplicate("deg**2", 3), tail}
        "QUATERNION" <> tail -> {List.duplicate("1", 4), tail}
      end

    if tail == "", do: base, else: base ++ List.duplicate("(deg/s)**2", 3)
  end

  def validate(:metadata, f, n),
    do: Layout.ordered(f["START_TIME"], f["STOP_TIME"], f, "STOP_TIME", n)

  def validate(kind, f, n) when kind in [:attitude, :determination] do
    att = String.upcase(f["ATT_TYPE"] || f["ATTITUDE_STATES"])
    rate = String.upcase(f["RATE_TYPE"] || f["RATE_STATES"] || "NONE")
    if att == "EULER_ANGLES", do: Ndm.Fields.require_fields(f, ["EULER_ROT_SEQ"], n)

    if f["EULER_ROT_SEQ"] && att != "EULER_ANGLES" && rate != "EULER_RATE",
      do: ParseError.fail(:unexpected_keyword, n, "EULER_ROT_SEQ")

    count = f["NUMBER_STATES"]

    if (kind == :attitude and count != @widths[att] + @widths[rate]) or
         (kind == :determination and is_integer(count) and rate != "NONE" and count < 6),
       do: ParseError.fail(:invalid_value, n, "NUMBER_STATES")
  end

  def validate(:physical, f, n) do
    if f["CP"], do: Ndm.Fields.require_fields(f, ["CP_REF_FRAME"], n)
  end

  def validate(:maneuver, f, n) do
    case {f["MAN_END_TIME"], f["MAN_DURATION"]} do
      {nil, nil} -> ParseError.fail(:missing_keyword, n, "MAN_END_TIME")
      {nil, _} -> :ok
      {stop, nil} -> Layout.ordered(f["MAN_BEGIN_TIME"], stop, f, "MAN_END_TIME", n)
      _ -> ParseError.fail(:unexpected_keyword, n, "MAN_DURATION")
    end

    purposes = Layout.csv(f["MAN_PURPOSE"])

    for {purpose, key} <- [
          {"MOM_DESAT", "TARGET_MOMENTUM"},
          {"ATT_ADJUST", "TARGET_ATTITUDE"},
          {"SPIN_RATE_ADJUST", "TARGET_SPINRATE"}
        ],
        purpose in purposes,
        do: Ndm.Fields.require_fields(f, [key], n)

    if f["TARGET_MOMENTUM"], do: Ndm.Fields.require_fields(f, ["TARGET_MOM_FRAME"], n)
  end

  def validate(:sensor, f, n) do
    if f["NUMBER_SENSOR_NOISE_COVARIANCE"] && f["SENSOR_NOISE_STDDEV"] &&
         tuple_size(f["SENSOR_NOISE_STDDEV"]) != f["NUMBER_SENSOR_NOISE_COVARIANCE"],
       do: ParseError.fail(:invalid_value, n, "SENSOR_NOISE_STDDEV")
  end

  def validate(_, _, _), do: :ok

  def output(:metadata, %{"CLASSIFICATION" => _}, :xml),
    do: ParseError.fail(:unrepresentable_xml, nil, "CLASSIFICATION")

  def output(:maneuver, f, :xml) do
    groups = [
      f["TARGET_MOMENTUM"] || f["TARGET_MOM_FRAME"],
      f["TARGET_ATTITUDE"],
      f["TARGET_SPINRATE"]
    ]

    if Enum.count(groups, & &1) > 1, do: ParseError.fail(:unrepresentable_xml, nil, "MAN_PURPOSE")
    f
  end

  def output(kind, f, :xml) when kind in [:attitude, :determination] do
    keys = if kind == :attitude, do: ["RATE_TYPE"], else: ["RATE_STATES", "COV_TYPE"]
    Map.reject(f, fn {k, v} -> k in keys and v == "NONE" end)
  end

  def output(_, f, _), do: f
end
