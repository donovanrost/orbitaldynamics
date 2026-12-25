defmodule Orbital.Ccsds.Cdm.Value do
  @moduledoc false
  alias Orbital.Ccsds.{Number, ParseError}

  @optional_xml ~w(AREA_PC AREA_DRG AREA_SRP MASS RECOMMENDED_OD_SPAN ACTUAL_OD_SPAN RESIDUALS_ACCEPTED MISS_DISTANCE RELATIVE_POSITION_R RELATIVE_POSITION_T RELATIVE_POSITION_N SCREEN_VOLUME_X SCREEN_VOLUME_Y SCREEN_VOLUME_Z)
  def unit!(_, u, u, _, _, _), do: :ok
  def unit!(key, nil, _, "1.0", format, _) when format != :kvn and key in @optional_xml, do: :ok
  def unit!(key, _, _, _, _, line), do: ParseError.fail(:invalid_unit, line, key)

  def kvn_value(value, key, line) do
    if value != "" and :binary.last(value) == ?] do
      case :binary.split(value, "[") do
        [before, suffix] when byte_size(before) > 0 and byte_size(suffix) > 1 ->
          unless :binary.last(before) == 32, do: ParseError.fail(:invalid_unit, line, key)

          {Orbital.Ccsds.Syntax.Kvn.trim_padding(before),
           binary_part(suffix, 0, byte_size(suffix) - 1)}

        _ ->
          {value, nil}
      end
    else
      {value, nil}
    end
  end

  def parse(_, "", key, _, _, line), do: ParseError.fail(:invalid_value, line, key)

  def parse(:epoch, text, key, _, _, line) do
    Orbital.Ccsds.Ndm.Fields.check_epoch(text, "UTC", line, key)
    text
  end

  @enums %{
    "OBJECT" => ~w(OBJECT1 OBJECT2),
    "COVARIANCE_METHOD" => ~w(CALCULATED DEFAULT),
    "REF_FRAME" => ~w(GCRF EME2000 ITRF),
    "ALT_COV_REF_FRAME" => ~w(GCRF EME2000 ITRF),
    "ALT_COV_TYPE" => ~w(XYZ CSIG3EIGVEC3),
    "SCREEN_VOLUME_FRAME" => ~w(RTN TVN),
    "SOLAR_RAD_PRESSURE" => ~w(YES NO),
    "EARTH_TIDES" => ~w(YES NO),
    "INTRACK_THRUST" => ~w(YES NO),
    "OBS_BEFORE_NEXT_MESSAGE" => ~w(YES NO UNKNOWN),
    "OPS_STATUS" =>
      ~w(BACKUP_STORAGE_STANDBY DEAD DECAYED DEGRADED_OPERATIONS EXTENDED_MISSION NONOPERATIONAL OPERATIONAL_MANEUVERABLE OPERATIONAL_NONMANEUVERABLE REENTRY_MODE UNKNOWN)
  }
  def parse(:text, text, key, v, _, line) do
    allowed =
      case {key, v} do
        {"SCREEN_VOLUME_SHAPE", "1.0"} -> ~w(ELLIPSOID BOX)
        {"SCREEN_VOLUME_SHAPE", _} -> ~w(ELLIPSOID BOX SPHERE)
        {"MANEUVERABLE", "1.0"} -> ~w(YES NO N/A)
        {"MANEUVERABLE", _} -> ~w(YES NO UNKNOWN)
        {"OBJECT_TYPE", _} -> ["PAYLOAD", "ROCKET BODY", "DEBRIS", "UNKNOWN", "OTHER"]
        _ -> @enums[key]
      end

    if v == "1.0" and
         key in ~w(ORIGINATOR MESSAGE_ID OBJECT_DESIGNATOR CATALOG_NAME) and
         not Regex.match?(~r/\A[A-Za-z0-9_-]+(?: +[A-Za-z0-9_-]+)*\z/, text),
       do: ParseError.fail(:invalid_value, line, key)

    if v == "1.0" and key == "INTERNATIONAL_DESIGNATOR" and text != "UNKNOWN" and
         not Regex.match?(~r/\A[0-9]{4}-[0-9]{3}[A-Z]{1,3}\z/, text),
       do: ParseError.fail(:invalid_value, line, key)

    value = if allowed || key == "SCREEN_TYPE", do: String.upcase(text), else: text
    if allowed && value not in allowed, do: ParseError.fail(:invalid_value, line, key)

    if key == "SCREEN_TYPE" and
         not Enum.all?(String.split(value, ","), &(String.trim(&1) in ~w(SHAPE PC PC_MAX))),
       do: ParseError.fail(:invalid_value, line, key)

    value
  end

  def parse(:integer, text, key, _, _, line) do
    case Integer.parse(text) do
      {n, ""} -> integer!(n, key, line)
      _ -> ParseError.fail(:invalid_integer, line, key)
    end
  end

  def parse(:number, text, key, _, _, line) do
    n = Number.read(text, line, key)

    number!(n, key, line)
  end

  def parse(:probability, text, key, _, _, line), do: probability(text, key, line)

  def parse(:probabilities, text, key, _, values, line) do
    case values["COLLISION_PERCENTILE"] do
      nil ->
        probability(text, key, line)

      percentiles ->
        items = String.split(text)

        unless length(items) == tuple_size(percentiles),
          do: ParseError.fail(:invalid_value, line, key)

        List.to_tuple(Enum.map(items, &probability(&1, key, line)))
    end
  end

  def parse(:percentiles, text, key, _, _, line) do
    for(
      item <- String.split(text),
      do:
        case Integer.parse(item) do
          {n, ""} -> percentile!(n, key, line)
          _ -> ParseError.fail(:invalid_value, line, key)
        end
    )
    |> List.to_tuple()
  end

  def parse(kind, text, key, _, _, line) when kind in [:vector3, :vector12] do
    items = String.split(text)

    unless length(items) == if(kind == :vector3, do: 3, else: 12),
      do: ParseError.fail(:invalid_value, line, key)

    List.to_tuple(Enum.map(items, &Number.read(&1, line, key)))
  end

  def integer!(n, _, _) when n in 0..2_147_483_647, do: n
  def integer!(_, key, line), do: ParseError.fail(:invalid_integer, line, key)
  def percentile!(n, _, _) when n in 0..100, do: n
  def percentile!(_, key, line), do: ParseError.fail(:invalid_value, line, key)

  defp probability(text, key, line) do
    n = Number.read(text, line, key)
    probability!(n, key, line)
  end

  def number!(n, key, line) do
    if (key == "RESIDUALS_ACCEPTED" and not (n >= 0 and n <= 100)) or
         (key in ~w(MASS SEDR RECOMMENDED_OD_SPAN ACTUAL_OD_SPAN WEIGHTED_RMS CD_AREA_OVER_MASS CR_AREA_OVER_MASS MISS_DISTANCE RELATIVE_SPEED SCREEN_VOLUME_X SCREEN_VOLUME_Y SCREEN_VOLUME_Z SCREEN_VOLUME_RADIUS HBR) and
            n < 0) or
         (String.starts_with?(key, "AREA_") and n < 0),
       do: ParseError.fail(:invalid_value, line, key)

    n
  end

  def probability!(n, key, line) do
    unless n >= 0 and n <= 1, do: ParseError.fail(:invalid_value, line, key)
    n
  end
end
