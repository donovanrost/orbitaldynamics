defmodule Orbital.Ccsds.Ocm.Layout do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, ParseError, Epoch}
  alias Orbital.Ccsds.Ocm.Fields
  @spherical ~w(deg deg deg deg km km/s)
  @kepler ~w(km n/a deg deg deg deg)
  @equinoctial ~w(km n/a n/a deg n/a n/a n/a)
  @elements %{
    "ADBARV" => @spherical,
    "LDBARV" => @spherical,
    "GEODETIC" => @spherical,
    "CARTP" => ~w(km km km),
    "CARTPV" => ~w(km km km km/s km/s km/s),
    "CARTPVA" => ~w(km km km km/s km/s km/s km/s**2 km/s**2 km/s**2),
    "DELAUNAY" => ~w(km**2/s km**2/s km**2/s deg deg deg),
    "DELAUNAYMOD" => ~w(km**0.5 km**0.5 km**0.5 deg deg deg),
    "EQUINOCTIAL" => @equinoctial,
    "EQUINOCTIALMOD" => @equinoctial,
    "KEPLERIAN" => @kepler,
    "KEPLERIANMEAN" => @kepler,
    "KEPLERIANMEANSGP-4" => @kepler ++ ["m**2/kg"],
    "ONSTATION" => ~w(km n/a n/a n/a n/a deg),
    "POINCARE" => ~w(deg km/s**0.5 km/s**0.5 km**2/s km/s**0.5 km/s**0.5)
  }
  @sigmas ~w(km km km) ++ List.duplicate("n/a", 9)
  @timed for k <- ~w(ADBARV CARTP CARTPV CARTPVA GEODETIC KEPLERIAN KEPLERIANMEAN LDBARV POINCARE),
             into: %{},
             do: {"T" <> k, ["s" | Map.fetch!(@elements, k)]}
  @covariance Map.merge(Map.merge(@elements, @timed), %{
                "SIG3EIGVEC3" => @sigmas,
                "TSIG3EIGVEC3" => ["s" | @sigmas],
                "TDELAUNAY" => ~w(s deg deg deg km**2/s km**2/s km**2/s),
                "TDELAUNAYMOD" => ~w(s deg deg deg km**0.5 km**0.5 km**0.5),
                "TEQUINOCTIAL_N" => ~w(s km n/a n/a n/a n/a deg),
                "TEQUINOCTIAL_P" => ~w(s km n/a n/a n/a n/a deg),
                "TEQUINOCTIALMOD_N" => ~w(s km n/a n/a n/a n/a deg),
                "TEQUINOCTIALMOD_P" => ~w(s km n/a n/a n/a n/a deg)
              })
  @maneuver %{
    "MAN_DURA" => "s",
    "DELTA_MASS" => "kg",
    "ACC_X" => "km/s**2",
    "ACC_Y" => "km/s**2",
    "ACC_Z" => "km/s**2",
    "ACC_INTERP" => "n/a",
    "ACC_MAG_SIGMA" => "%",
    "ACC_DIR_SIGMA" => "deg",
    "DV_X" => "km/s",
    "DV_Y" => "km/s",
    "DV_Z" => "km/s",
    "DV_MAG_SIGMA" => "%",
    "DV_DIR_SIGMA" => "deg",
    "THR_X" => "N",
    "THR_Y" => "N",
    "THR_Z" => "N",
    "THR_EFFIC" => "n/a",
    "THR_INTERP" => "n/a",
    "THR_ISP" => "s",
    "THR_MAG_SIGMA" => "%",
    "THR_DIR_SIGMA" => "deg",
    "DEPLOY_ID" => "n/a",
    "DEPLOY_DV_X" => "km/s",
    "DEPLOY_DV_Y" => "km/s",
    "DEPLOY_DV_Z" => "km/s",
    "DEPLOY_MASS" => "kg",
    "DEPLOY_DV_SIGMA" => "%",
    "DEPLOY_DIR_SIGMA" => "deg",
    "DEPLOY_DV_RATIO" => "n/a",
    "DEPLOY_DV_CDA" => "m**2"
  }
  def dimension(type), do: length(Map.fetch!(@covariance, type))
  def csv(text), do: text |> String.split(",") |> Enum.map(&String.trim/1)

  def new(:trajectory, f, _, n) do
    units = @elements[f["TRAJ_TYPE"]] || ParseError.fail(:unsupported_element_set, n, "TRAJ_TYPE")
    check_units(f, "TRAJ_UNITS", units, n)
    {"trajLine", length(units), nil}
  end

  def new(:covariance, f, _, n) do
    type = f["COV_TYPE"]
    units = @covariance[type] || ParseError.fail(:unsupported_covariance_type, n, "COV_TYPE")
    check_units(f, "COV_UNITS", units, n)
    d = length(units)

    width =
      cond do
        type in ~w(SIG3EIGVEC3 TSIG3EIGVEC3) -> d
        f["COV_ORDERING"] in ~w(LTM UTM) -> div(d * (d + 1), 2)
        true -> d * d
      end

    {"covLine", width, nil}
  end

  def new(:maneuver, f, m, n) do
    [time | cols] = csv(f["MAN_COMPOSITION"])
    deployment = f["MAN_DEVICE_ID"] == "DEPLOY"

    unless time in ~w(TIME_ABSOLUTE TIME_RELATIVE) and cols != [] and Enum.uniq(cols) == cols and
             Enum.all?(
               cols,
               &(Map.has_key?(@maneuver, &1) and String.starts_with?(&1, "DEPLOY_") == deployment)
             ),
           do: ParseError.fail(:invalid_composition, n, "MAN_COMPOSITION")

    check_units(f, "MAN_UNITS", Enum.map(cols, &Map.fetch!(@maneuver, &1)), n)

    if f["DC_TYPE"] != "CONTINUOUS" do
      Ndm.Fields.require_fields(
        f,
        ~w(DC_WIN_OPEN DC_WIN_CLOSE DC_EXEC_START DC_EXEC_STOP DC_REF_TIME DC_TIME_PULSE_DURATION DC_TIME_PULSE_PERIOD),
        n
      )

      if f["DC_TYPE"] == "TIME_AND_ANGLE",
        do:
          Ndm.Fields.require_fields(
            f,
            ~w(DC_REF_DIR DC_BODY_FRAME DC_BODY_TRIGGER DC_PA_START_ANGLE DC_PA_STOP_ANGLE),
            n
          )
    end

    for {a, b} <- [
          {"DC_WIN_OPEN", "DC_EXEC_START"},
          {"DC_EXEC_START", "DC_EXEC_STOP"},
          {"DC_EXEC_STOP", "DC_WIN_CLOSE"},
          {"DC_TIME_PULSE_DURATION", "DC_TIME_PULSE_PERIOD"},
          {"DC_MIN_CYCLES", "DC_MAX_CYCLES"}
        ],
        do: ordered(f[a], f[b], m, b, n)

    {"manLine", length(cols), {time, cols}}
  end

  defp check_units(f, k, expected, n) do
    if text = f[k] do
      unless String.starts_with?(text, "[") and String.ends_with?(text, "]") and
               csv(binary_part(text, 1, byte_size(text) - 2)) == expected,
             do: ParseError.fail(:invalid_unit, n, k)
    end
  end

  def ordered(nil, _, _, _, _), do: :ok
  def ordered(_, nil, _, _, _), do: :ok

  def ordered(a, b, m, k, n) when is_binary(a) and is_binary(b) do
    if Ndm.Fields.check_epoch(a, m["TIME_SYSTEM"], n, k) >
         Ndm.Fields.check_epoch(b, m["TIME_SYSTEM"], n, k),
       do: ParseError.fail(:invalid_interval, n, k)
  end

  def ordered(a, b, m, k, n) do
    with {:ok, x} <- relative(a, m),
         {:ok, y} <- relative(b, m),
         true <- x > y,
         do: ParseError.fail(:invalid_interval, n, k)
  end

  defp relative(v, _) when is_number(v), do: {:ok, v}
  defp relative(v, m), do: Epoch.elapsed(v, m["EPOCH_TZERO"], m["TIME_SYSTEM"])

  def parse({key, width, composition}, text, format, n) do
    parts =
      if :binary.match(text, "\t") == :nomatch and :binary.match(text, "\r") == :nomatch and
           :binary.match(text, "\n") == :nomatch,
         do: :binary.split(text, " ", [:global, :trim_all]),
         else: String.split(text)

    unless length(parts) == width + 1, do: ParseError.fail(:invalid_row_width, n, key)
    [time | values] = parts

    tag =
      if :binary.match(time, "T") == :nomatch,
        do: Fields.number(time, format, n, key),
        else: :binary.copy(time)

    data =
      case composition do
        nil ->
          Enum.map(values, &Fields.number(&1, format, n, key))

        {_, cols} ->
          Enum.zip_with(cols, values, fn
            "DEPLOY_ID", v -> :binary.copy(v)
            c, "ON" when c in ["THR_INTERP", "ACC_INTERP"] -> :on
            c, "OFF" when c in ["THR_INTERP", "ACC_INTERP"] -> :off
            c, v -> Fields.number(v, format, n, c)
          end)
      end

    List.to_tuple([tag | data])
  end

  def check({key, width, composition}, row, scale, last, n) do
    unless is_tuple(row) and tuple_size(row) == width + 1,
      do: ParseError.fail(:invalid_row_width, n, key)

    tag = elem(row, 0)

    order =
      cond do
        is_binary(tag) -> Ndm.Fields.check_epoch(tag, scale, n, key)
        is_number(tag) -> tag
        true -> ParseError.fail(:invalid_epoch, n, key)
      end

    if last != nil do
      if is_tuple(order) != is_tuple(last), do: ParseError.fail(:mixed_time_tags, n, key)
      if order <= last, do: ParseError.fail(:non_increasing_time, n, key)
    end

    if composition do
      {time, cols} = composition
      if time == "TIME_ABSOLUTE" != is_binary(tag), do: ParseError.fail(:invalid_epoch, n, time)

      Enum.zip_with(cols, tl(Tuple.to_list(row)), fn k, v ->
        ok =
          case k do
            "DEPLOY_ID" ->
              is_binary(v) and v != "" and not String.contains?(v, [" ", "\t", "\n", "\r", "="])

            c when c in ["THR_INTERP", "ACC_INTERP"] ->
              v in [:on, :off]

            "DEPLOY_MASS" ->
              is_number(v) and v <= 0

            _ ->
              is_number(v)
          end

        unless ok, do: ParseError.fail(:invalid_value, n, k)
      end)
    end

    order
  end
end
