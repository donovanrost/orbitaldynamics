defmodule Orbital.Ccsds.Ocm.Fields do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, Number, ParseError}
  # Tables 6-2 through 6-11, in XML sequence order. The last column is
  # :optional, :required or the mandatory field's implicit value.
  @tables %{
    header: [
      {"CLASSIFICATION", :text, nil, :optional},
      {"CREATION_DATE", :epoch, nil, :required},
      {"ORIGINATOR", :text, nil, :required},
      {"MESSAGE_ID", :text, nil, :optional}
    ],
    metadata: [
      {"OBJECT_NAME", :text, nil, :optional},
      {"INTERNATIONAL_DESIGNATOR", :text, nil, :optional},
      {"CATALOG_NAME", :text, nil, :optional},
      {"OBJECT_DESIGNATOR", :text, nil, :optional},
      {"ALTERNATE_NAMES", :text, nil, :optional},
      {"ORIGINATOR_POC", :text, nil, :optional},
      {"ORIGINATOR_POSITION", :text, nil, :optional},
      {"ORIGINATOR_PHONE", :text, nil, :optional},
      {"ORIGINATOR_EMAIL", :text, nil, :optional},
      {"ORIGINATOR_ADDRESS", :text, nil, :optional},
      {"TECH_ORG", :text, nil, :optional},
      {"TECH_POC", :text, nil, :optional},
      {"TECH_POSITION", :text, nil, :optional},
      {"TECH_PHONE", :text, nil, :optional},
      {"TECH_EMAIL", :text, nil, :optional},
      {"TECH_ADDRESS", :text, nil, :optional},
      {"PREVIOUS_MESSAGE_ID", :text, nil, :optional},
      {"NEXT_MESSAGE_ID", :text, nil, :optional},
      {"ADM_MSG_LINK", :text, nil, :optional},
      {"CDM_MSG_LINK", :text, nil, :optional},
      {"PRM_MSG_LINK", :text, nil, :optional},
      {"RDM_MSG_LINK", :text, nil, :optional},
      {"TDM_MSG_LINK", :text, nil, :optional},
      {"OPERATOR", :text, nil, :optional},
      {"OWNER", :text, nil, :optional},
      {"COUNTRY", :text, nil, :optional},
      {"CONSTELLATION", :text, nil, :optional},
      {"OBJECT_TYPE",
       [
         "PAYLOAD",
         "payload",
         "ROCKET BODY",
         "rocket body",
         "DEBRIS",
         "debris",
         "UNKNOWN",
         "unknown",
         "OTHER",
         "other"
       ], nil, :optional},
      {"TIME_SYSTEM", :text, nil, "UTC"},
      {"EPOCH_TZERO", :epoch, nil, :required},
      {"OPS_STATUS", :text, nil, :optional},
      {"ORBIT_CATEGORY", :text, nil, :optional},
      {"OCM_DATA_ELEMENTS", :text, nil, :optional},
      {"SCLK_OFFSET_AT_EPOCH", :real, "s", :optional},
      {"SCLK_SEC_PER_SI_SEC", :positive, "s", :optional},
      {"PREVIOUS_MESSAGE_EPOCH", :tag, nil, :optional},
      {"NEXT_MESSAGE_EPOCH", :tag, nil, :optional},
      {"START_TIME", :tag, nil, :optional},
      {"STOP_TIME", :tag, nil, :optional},
      {"TIME_SPAN", :days, "d", :optional},
      {"TAIMUTC_AT_TZERO", :real, "s", :optional},
      {"NEXT_LEAP_EPOCH", :epoch, nil, :optional},
      {"NEXT_LEAP_TAIMUTC", :real, "s", :optional},
      {"UT1MUTC_AT_TZERO", :real, "s", :optional},
      {"EOP_SOURCE", :text, nil, :optional},
      {"INTERP_METHOD_EOP", :text, nil, :optional},
      {"CELESTIAL_SOURCE", :text, nil, :optional}
    ],
    trajectory: [
      {"TRAJ_ID", :text, nil, :optional},
      {"TRAJ_PREV_ID", :text, nil, :optional},
      {"TRAJ_NEXT_ID", :text, nil, :optional},
      {"TRAJ_BASIS", ~w(PREDICTED DETERMINED TELEMETRY SIMULATED OTHER), nil, :optional},
      {"TRAJ_BASIS_ID", :text, nil, :optional},
      {"INTERPOLATION", :text, nil, :optional},
      {"INTERPOLATION_DEGREE", :positive_integer, nil, :optional},
      {"PROPAGATOR", :text, nil, :optional},
      {"CENTER_NAME", :text, nil, "EARTH"},
      {"TRAJ_REF_FRAME", :text, nil, "ICRF3"},
      {"TRAJ_FRAME_EPOCH", :tag, nil, :optional},
      {"USEABLE_START_TIME", :tag, nil, :optional},
      {"USEABLE_STOP_TIME", :tag, nil, :optional},
      {"ORB_REVNUM", :count, nil, :optional},
      {"ORB_REVNUM_BASIS", :basis, nil, :optional},
      {"TRAJ_TYPE", :text, nil, "CARTPV"},
      {"ORB_AVERAGING", :text, nil, :optional},
      {"TRAJ_UNITS", :text, nil, :optional}
    ],
    physical: [
      {"MANUFACTURER", :text, nil, :optional},
      {"BUS_MODEL", :text, nil, :optional},
      {"DOCKED_WITH", :text, nil, :optional},
      {"DRAG_CONST_AREA", :nonnegative, "m**2", :optional},
      {"DRAG_COEFF_NOM", :positive, nil, :optional},
      {"DRAG_UNCERTAINTY", :percent, "%", :optional},
      {"INITIAL_WET_MASS", :nonnegative, "kg", :optional},
      {"WET_MASS", :nonnegative, "kg", :optional},
      {"DRY_MASS", :nonnegative, "kg", :optional},
      {"OEB_PARENT_FRAME", :text, nil, :optional},
      {"OEB_PARENT_FRAME_EPOCH", :tag, nil, :optional},
      {"OEB_Q1", :real, nil, :optional},
      {"OEB_Q2", :real, nil, :optional},
      {"OEB_Q3", :real, nil, :optional},
      {"OEB_QC", :real, nil, :optional},
      {"OEB_MAX", :real, "m", :optional},
      {"OEB_INT", :real, "m", :optional},
      {"OEB_MIN", :real, "m", :optional},
      {"AREA_ALONG_OEB_MAX", :nonnegative, "m**2", :optional},
      {"AREA_ALONG_OEB_INT", :nonnegative, "m**2", :optional},
      {"AREA_ALONG_OEB_MIN", :nonnegative, "m**2", :optional},
      {"AREA_MIN_FOR_PC", :nonnegative, "m**2", :optional},
      {"AREA_MAX_FOR_PC", :nonnegative, "m**2", :optional},
      {"AREA_TYP_FOR_PC", :nonnegative, "m**2", :optional},
      {"RCS", :nonnegative, "m**2", :optional},
      {"RCS_MIN", :nonnegative, "m**2", :optional},
      {"RCS_MAX", :nonnegative, "m**2", :optional},
      {"SRP_CONST_AREA", :nonnegative, "m**2", :optional},
      {"SOLAR_RAD_COEFF", :real, nil, :optional},
      {"SOLAR_RAD_UNCERTAINTY", :percent, "%", :optional},
      {"VM_ABSOLUTE", :real, nil, :optional},
      {"VM_APPARENT_MIN", :real, nil, :optional},
      {"VM_APPARENT", :real, nil, :optional},
      {"VM_APPARENT_MAX", :real, nil, :optional},
      {"REFLECTANCE", :probability, nil, :optional},
      {"ATT_CONTROL_MODE", :text, nil, :optional},
      {"ATT_ACTUATOR_TYPE", :text, nil, :optional},
      {"ATT_KNOWLEDGE", :angle, "deg", :optional},
      {"ATT_CONTROL", :angle, "deg", :optional},
      {"ATT_POINTING", :angle, "deg", :optional},
      {"AVG_MANEUVER_FREQ", :real, "#/yr", :optional},
      {"MAX_THRUST", :real, "N", :optional},
      {"DV_BOL", :real, "km/s", :optional},
      {"DV_REMAINING", :real, "km/s", :optional},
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
      {"COV_NEXT_ID", :text, nil, :optional},
      {"COV_BASIS", ~w(PREDICTED DETERMINED EMPIRICAL SIMULATED OTHER), nil, :optional},
      {"COV_BASIS_ID", :text, nil, :optional},
      {"COV_REF_FRAME", :text, nil, "TNW_INERTIAL"},
      {"COV_FRAME_EPOCH", :tag, nil, :optional},
      {"COV_SCALE_MIN", :real, nil, :optional},
      {"COV_SCALE_MAX", :real, nil, :optional},
      {"COV_CONFIDENCE", :percent, "%", :optional},
      {"COV_TYPE", :text, nil, "CARTPV"},
      {"COV_ORDERING", ~w(LTM UTM FULL LTMWCC UTMWCC), nil, "LTM"},
      {"COV_UNITS", :text, nil, :optional}
    ],
    maneuver: [
      {"MAN_ID", :text, nil, :required},
      {"MAN_PREV_ID", :text, nil, :optional},
      {"MAN_NEXT_ID", :text, nil, :optional},
      {"MAN_BASIS", ~w(CANDIDATE PLANNED ANTICIPATED TELEMETRY DETERMINED SIMULATED OTHER), nil,
       :optional},
      {"MAN_BASIS_ID", :text, nil, :optional},
      {"MAN_DEVICE_ID", :text, nil, :required},
      {"MAN_PREV_EPOCH", :tag, nil, :optional},
      {"MAN_NEXT_EPOCH", :tag, nil, :optional},
      {"MAN_PURPOSE", :text, nil, :optional},
      {"MAN_PRED_SOURCE", :text, nil, :optional},
      {"MAN_REF_FRAME", :text, nil, "TNW_INERTIAL"},
      {"MAN_FRAME_EPOCH", :tag, nil, :optional},
      {"GRAV_ASSIST_NAME", :text, nil, :optional},
      {"DC_TYPE", ~w(CONTINUOUS TIME TIME_AND_ANGLE), nil, "CONTINUOUS"},
      {"DC_WIN_OPEN", :tag, nil, :optional},
      {"DC_WIN_CLOSE", :tag, nil, :optional},
      {"DC_MIN_CYCLES", :count, nil, :optional},
      {"DC_MAX_CYCLES", :positive_integer, nil, :optional},
      {"DC_EXEC_START", :tag, nil, :optional},
      {"DC_EXEC_STOP", :tag, nil, :optional},
      {"DC_REF_TIME", :tag, nil, :optional},
      {"DC_TIME_PULSE_DURATION", :nonnegative, "s", :optional},
      {"DC_TIME_PULSE_PERIOD", :nonnegative, "s", :optional},
      {"DC_REF_DIR", :vector, nil, :optional},
      {"DC_BODY_FRAME", :text, nil, :optional},
      {"DC_BODY_TRIGGER", :vector, nil, :optional},
      {"DC_PA_START_ANGLE", :angle, "deg", :optional},
      {"DC_PA_STOP_ANGLE", :angle, "deg", :optional},
      {"MAN_COMPOSITION", :text, nil, :required},
      {"MAN_UNITS", :text, nil, :optional}
    ],
    perturbations: [
      {"ATMOSPHERIC_MODEL", :text, nil, :optional},
      {"GRAVITY_MODEL", :text, nil, :optional},
      {"EQUATORIAL_RADIUS", :real, "km", :optional},
      {"GM", :positive, "km**3/s**2", :optional},
      {"N_BODY_PERTURBATIONS", :text, nil, :optional},
      {"CENTRAL_BODY_ROTATION", :real, "deg/s", :optional},
      {"OBLATE_FLATTENING", :positive, nil, :optional},
      {"OCEAN_TIDES_MODEL", :text, nil, :optional},
      {"SOLID_TIDES_MODEL", :text, nil, :optional},
      {"REDUCTION_THEORY", :text, nil, :optional},
      {"ALBEDO_MODEL", :text, nil, :optional},
      {"ALBEDO_GRID_SIZE", :positive_integer, nil, :optional},
      {"SHADOW_MODEL", :text, nil, :optional},
      {"SHADOW_BODIES", :text, nil, :optional},
      {"SRP_MODEL", :text, nil, :optional},
      {"SW_DATA_SOURCE", :text, nil, :optional},
      {"SW_DATA_EPOCH", :tag, nil, :optional},
      {"SW_INTERP_METHOD", :text, nil, :optional},
      {"FIXED_GEOMAG_KP", :real, "nT", :optional},
      {"FIXED_GEOMAG_AP", :real, "nT", :optional},
      {"FIXED_GEOMAG_DST", :real, "nT", :optional},
      {"FIXED_F10P7", :real, "SFU", :optional},
      {"FIXED_F10P7_MEAN", :real, "SFU", :optional},
      {"FIXED_M10P7", :real, "SFU", :optional},
      {"FIXED_M10P7_MEAN", :real, "SFU", :optional},
      {"FIXED_S10P7", :real, "SFU", :optional},
      {"FIXED_S10P7_MEAN", :real, "SFU", :optional},
      {"FIXED_Y10P7", :real, "SFU", :optional},
      {"FIXED_Y10P7_MEAN", :real, "SFU", :optional}
    ],
    orbit_determination: [
      {"OD_ID", :text, nil, :required},
      {"OD_PREV_ID", :text, nil, :optional},
      {"OD_METHOD", :text, nil, :required},
      {"OD_EPOCH", :tag, nil, :required},
      {"DAYS_SINCE_FIRST_OBS", :days, "d", :optional},
      {"DAYS_SINCE_LAST_OBS", :days, "d", :optional},
      {"RECOMMENDED_OD_SPAN", :days, "d", :optional},
      {"ACTUAL_OD_SPAN", :days, "d", :optional},
      {"OBS_AVAILABLE", :positive_integer, nil, :optional},
      {"OBS_USED", :positive_integer, nil, :optional},
      {"TRACKS_AVAILABLE", :positive_integer, nil, :optional},
      {"TRACKS_USED", :positive_integer, nil, :optional},
      {"MAXIMUM_OBS_GAP", :days, "d", :optional},
      {"OD_EPOCH_EIGMAJ", :real, "m", :optional},
      {"OD_EPOCH_EIGINT", :real, "m", :optional},
      {"OD_EPOCH_EIGMIN", :real, "m", :optional},
      {"OD_MAX_PRED_EIGMAJ", :real, "m", :optional},
      {"OD_MIN_PRED_EIGMIN", :real, "m", :optional},
      {"OD_CONFIDENCE", :percent, "%", :optional},
      {"GDOP", :nonnegative, nil, :optional},
      {"SOLVE_N", :positive_integer, nil, :optional},
      {"SOLVE_STATES", :text, nil, :optional},
      {"CONSIDER_N", :positive_integer, nil, :optional},
      {"CONSIDER_PARAMS", :text, nil, :optional},
      {"SEDR", :nonnegative, "W/kg", :optional},
      {"SENSORS_N", :positive_integer, nil, :optional},
      {"SENSORS", :text, nil, :optional},
      {"WEIGHTED_RMS", :nonnegative, nil, :optional},
      {"DATA_TYPES", :text, nil, :optional}
    ],
    user_defined: []
  }
  @lookup for {kind, table} <- @tables,
              {key, type, unit, _} <- table,
              into: %{},
              do: {{kind, key}, {type, unit}}
  def table(kind), do: Map.fetch!(@tables, kind)

  def spec(kind, key, n),
    do: Map.get(@lookup, {kind, key}) || ParseError.fail(:unknown_keyword, n, key)

  def defaults(kind, fields, n) do
    Enum.reduce(table(kind), fields, fn {key, _, _, default}, m ->
      cond do
        Map.has_key?(m, key) or default == :optional -> m
        default == :required -> ParseError.fail(:missing_keyword, n, key)
        true -> Map.put(m, key, default)
      end
    end)
  end

  def effective(kind, f, m) do
    f = defaults(kind, f, nil)

    case kind do
      :trajectory ->
        f
        |> Map.put_new("TRAJ_FRAME_EPOCH", m["EPOCH_TZERO"])
        |> Map.put_new("ORB_AVERAGING", "OSCULATING")
        |> maybe("INTERPOLATION_DEGREE", 3, f["INTERPOLATION"] not in [nil, "PROPAGATE"])
        |> maybe("ORB_REVNUM_BASIS", 0, Map.has_key?(f, "ORB_REVNUM"))

      :covariance ->
        Map.put_new(f, "COV_FRAME_EPOCH", m["EPOCH_TZERO"])

      :physical ->
        f
        |> maybe("OEB_PARENT_FRAME", "RSW_ROTATING", Map.has_key?(f, "OEB_QC"))
        |> maybe(
          "OEB_PARENT_FRAME_EPOCH",
          m["EPOCH_TZERO"],
          Map.has_key?(f, "OEB_PARENT_FRAME") or Map.has_key?(f, "OEB_QC")
        )

      _ ->
        f
    end
  end

  defp maybe(m, k, v, true), do: Map.put_new(m, k, v)
  defp maybe(m, _, _, false), do: m

  def parse(kind, key, text, unit, format, n) do
    {type, expected} = spec(kind, key, n)

    # The Blue Book suggests basis labels. Only the schemas restrict these two.
    type = if format == :kvn and key in ["TRAJ_BASIS", "COV_BASIS"], do: :text, else: type
    raw = text

    {text, unit} =
      if format == :kvn and type not in [:text] and not is_list(type),
        do: Orbital.Ccsds.Syntax.Kvn.split_unit(text),
        else: {text, unit}

    if format == :kvn and unit != nil and raw != text and :binary.at(raw, byte_size(text)) != 32,
      do: ParseError.fail(:invalid_unit, n, key)

    if unit != nil and unit != expected, do: ParseError.fail(:invalid_unit, n, key)
    if text == "", do: ParseError.fail(:invalid_value, n, key)

    v =
      cond do
        type in [:text, :epoch] or is_list(type) ->
          :binary.copy(text)

        type == :tag and String.contains?(text, "T") ->
          :binary.copy(text)

        type == :vector ->
          text |> String.split() |> Enum.map(&number(&1, format, n, key)) |> List.to_tuple()

        type in [:positive_integer, :count, :basis] ->
          case Integer.parse(text) do
            {i, ""} -> i
            _ -> ParseError.fail(:invalid_integer, n, key)
          end

        true ->
          number(text, format, n, key)
      end

    unless valid?(type, v, format), do: ParseError.fail(:invalid_value, n, key)
    v
  end

  def number(text, :kvn, n, k), do: Number.read(text, n, k)
  def number(text, :xml, n, k), do: Number.xml(text, n, k)
  defp valid?(type, v, _) when is_list(type), do: v in type
  defp valid?(:basis, v, _), do: v in [0, 1]
  defp valid?(:vector, v, _), do: tuple_size(v) == 3
  defp valid?(:angle, v, :xml), do: v >= -360 and v < 360
  defp valid?(:days, v, :xml), do: v >= 0
  defp valid?(:percent, v, _), do: v >= 0 and v <= 100
  defp valid?(:probability, v, _), do: v >= 0 and v <= 1
  defp valid?(type, v, _) when type in [:positive, :positive_integer], do: v > 0
  defp valid?(type, v, _) when type in [:count, :nonnegative], do: v >= 0
  defp valid?(_, _, _), do: true

  def epochs(kind, fields, scale, n) do
    for {key, type, _, _} <- table(kind), type in [:epoch, :tag], is_binary(fields[key]) do
      Ndm.Fields.check_epoch(
        fields[key],
        if(key == "NEXT_LEAP_EPOCH" or (key == "EPOCH_TZERO" and scale == "SCLK"),
          do: "UTC",
          else: scale
        ),
        n,
        key
      )
    end

    :ok
  end
end
