defmodule Orbital.Ccsds.Cdm.Coordination.Fields do
  @moduledoc false
  import Bitwise
  alias Orbital.Ccsds.{Cdm, ParseError}
  alias Orbital.Ccsds.Cdm.{Builder, Fields, Rules, Value}
  alias Orbital.Ccsds.Ndm.Fields, as: Common

  @volume ~w(SCREEN_VOLUME_X SCREEN_VOLUME_Y SCREEN_VOLUME_Z)
  @vectors ~w(RELATIVE_POSITION_R RELATIVE_POSITION_T RELATIVE_POSITION_N RELATIVE_VELOCITY_R RELATIVE_VELOCITY_T RELATIVE_VELOCITY_N)
  @draft @vectors ++ @volume ++ ~w(APPROACH_ANGLE SCREEN_VOLUME_FRAME SCREEN_VOLUME_SHAPE)
  @user ~w(MEETS_ALERTABLE_CRITERIA RUN_ID CORRELATION_ID DILUTION_STATUS DILUTION_SIGNIFICANCE ENVIRONMENTAL_IMPACT_FRAGMENTATION FRAGMENTATION_MODEL)
  @sections [
    header: Fields.keys(:header),
    relative:
      ~w(CONJUNCTION_ID TCA MISS_DISTANCE MAHALANOBIS_DISTANCE RELATIVE_SPEED APPROACH_ANGLE START_SCREEN_PERIOD STOP_SCREEN_PERIOD SCREEN_VOLUME_FRAME SCREEN_VOLUME_SHAPE SCREEN_PC_THRESHOLD COLLISION_PROBABILITY COLLISION_PROBABILITY_METHOD COLLISION_MAX_PROBABILITY COLLISION_MAX_PC_METHOD) ++
        @vectors ++ @volume,
    metadata:
      ~w(OBJECT OBJECT_DESIGNATOR CATALOG_NAME OBJECT_NAME INTERNATIONAL_DESIGNATOR OBJECT_TYPE OPS_STATUS OPERATOR_ORGANIZATION OPERATOR_PHONE OPERATOR_EMAIL EPHEMERIS_NAME COVARIANCE_METHOD MANEUVERABLE ORBIT_CENTER REF_FRAME GRAVITY_MODEL ATMOSPHERIC_MODEL N_BODY_PERTURBATIONS SOLAR_RAD_PRESSURE EARTH_TIDES INTRACK_THRUST),
    od:
      ~w(TIME_LASTOB_START TIME_LASTOB_END RECOMMENDED_OD_SPAN ACTUAL_OD_SPAN OBS_AVAILABLE OBS_USED TRACKS_AVAILABLE TRACKS_USED RESIDUALS_ACCEPTED WEIGHTED_RMS),
    additional:
      ~w(AREA_PC MASS HBR CD_AREA_OVER_MASS CR_AREA_OVER_MASS THRUST_ACCELERATION SEDR APOAPSIS_ALTITUDE PERIAPSIS_ALTITUDE INCLINATION),
    state: Fields.state_keys(),
    rtn: Enum.take(Fields.keys(:rtn), 21),
    covariance_metadata:
      ~w(DENSITY_FORECAST_UNCERTAINTY SCREENING_DATA_SOURCE DCP_SENSITIVITY_VECTOR_POSITION DCP_SENSITIVITY_VECTOR_VELOCITY)
  ]
  @entries (for {block, keys} <- @sections,
                {key, kind, unit} <- Fields.specs("2.0", block),
                key in keys,
                n <- if(block in [:header, :relative], do: [0], else: [1, 2]) do
              name = if n == 0, do: key, else: "SAT#{n}_" <> key
              {name, {n, block, key, kind, unit}}
            end)
  @values Map.new(@entries)
          |> Map.merge(Map.new(@user, &{"USER_DEFINED_" <> &1, {0, :user, &1, :text, nil}}))
          |> Map.put("CORRELATION_ID", {0, :user, "CORRELATION_ID", :text, nil})
          |> Map.put("TRACSS_CDM_VERS", {0, :version, "TRACSS_CDM_VERS", :text, nil})
  @units for {name, {_, _, k, _, u}} <- @entries,
             u != nil or k == "MAHALANOBIS_DISTANCE",
             into: %{},
             do: {name <> "_UNIT", {name, k, u}}
  @draft_names for n <- [1, 2], k <- @draft, suffix <- ["", "_UNIT"], do: "SAT#{n}_#{k}#{suffix}"
  def spec(name, line) do
    case @values do
      %{^name => spec} -> spec
      _ when name in @draft_names -> ParseError.fail(:superseded_profile_keyword, line, name)
      _ -> extension(name, line)
    end
  end

  defp extension("USER_DEFINED_" <> key, line) do
    Rules.user!("2.0", 1, key, line)
    {0, :user, :binary.copy(key), :text, nil}
  end

  defp extension(name, line), do: ParseError.fail(:unknown_keyword, line, name)

  def section("CONJUNCTION_ID", _), do: "header"
  def section(k, _) when k in @vectors, do: "relativeStateVector"

  def section(_, block),
    do:
      %{
        header: "header",
        relative: "relativeMetadataData",
        metadata: "metadata",
        od: "odParameters",
        additional: "additionalParameters",
        state: "stateVector",
        rtn: "covarianceMatrix",
        covariance_metadata: "additionalParameters",
        user: "userDefinedParameters"
      }[block]

  # A record is assembled by section, independently of the order of JSON keys.
  def new, do: {%{}, %{}, %{}, []}

  # Compile wire names once. Bit sets track duplicates and populated values
  # separately, since even an empty field must reserve its name.
  @bits Map.keys(@values) |> Enum.with_index() |> Map.new(fn {key, i} -> {key, 1 <<< i} end)
  @columns Map.merge(
             Map.new(@values, fn {k, v} -> {k, {k, @bits[k], v}} end),
             Map.new(@units, fn {k, {base, key, u}} ->
               {k, {k, @bits[base] <<< map_size(@values), {:unit, key, u}}}
             end)
           )
  def column(name, line) do
    case @columns do
      %{^name => col} -> col
      _ -> {:binary.copy(name), :extension, spec(name, line)}
    end
  end

  def header(cells) do
    seen =
      Enum.reduce(cells, %{}, fn key, seen ->
        if is_map_key(seen, key), do: ParseError.fail(:duplicate_keyword, 1, key)
        Map.put(seen, key, true)
      end)

    Enum.map(cells, fn key ->
      case @units do
        %{^key => {base, _, _}} when not is_map_key(seen, base) ->
          ParseError.fail(:orphan_unit, 1, key)

        _ ->
          column(key, 1)
      end
    end)
  end

  def start_row, do: {new(), 0, 0}

  def flat(pairs, format, line) do
    state =
      Enum.reduce(pairs, start_row(), fn {col, text}, acc ->
        push(col, text, acc, format, line)
      end)

    end_row(state, format, line)
  end

  # Extension names have no assigned bit. Reserve them even when blank.
  def push({name, :extension, entry}, text, {blocks, seen, blank}, format, line) do
    header = elem(blocks, 0)
    if is_map_key(header, name), do: ParseError.fail(:duplicate_keyword, line, name)
    blocks = put_elem(blocks, 0, Map.put(header, name, true))
    push({name, 0, entry}, text, {blocks, seen, blank}, format, line)
  end

  def push({name, bit, entry}, text, {blocks, seen, blank}, format, line) do
    if (seen &&& bit) != 0, do: ParseError.fail(:duplicate_keyword, line, name)
    unless is_binary(text), do: ParseError.fail(:expected_string, line, name)
    seen = seen ||| bit

    case entry do
      _ when text == "" ->
        {blocks, seen, blank ||| bit}

      {:unit, k, u} ->
        unit!(k, text, u, format, line, name)
        {blocks, seen, blank}

      _ ->
        {put(blocks, entry, name, text, nil, format, line), seen, blank}
    end
  end

  def end_row({blocks, seen, blank}, format, line) do
    # Unit bits occupy the upper half in the same order as the values.
    present = bxor(seen, blank)
    units = present >>> map_size(@values)

    if (seen &&& units) != units do
      {key, _} = Enum.find(@bits, fn {_, b} -> (b &&& units) != 0 and (b &&& seen) == 0 end)
      ParseError.fail(:orphan_unit, line, key <> "_UNIT")
    end

    finish(blocks, format, line)
  end

  def put(blocks, {n, block, k, kind, u}, name, text, unit, format, line) do
    if unit != nil or format == :xml, do: unit!(k, unit, u, format, line, name)

    cond do
      text == "" ->
        blocks

      block == :version ->
        if text != "2.0", do: ParseError.fail(:unsupported_version, line, name)
        put_elem(blocks, 0, Map.put(elem(blocks, 0), :version, text))

      block == :user ->
        Rules.user!("2.0", 1, k, line)
        users = elem(blocks, 3)

        case List.keyfind(users, k, 0) do
          nil -> put_elem(blocks, 3, [{k, :binary.copy(text)} | users])
          {_, ^text} -> blocks
          _ -> ParseError.fail(:conflicting_keyword, line, name)
        end

      true ->
        value = parse(k, kind, text, unit, line)

        if k == "OBJECT" and value != elem({nil, "OBJECT1", "OBJECT2"}, n),
          do: ParseError.fail(:invalid_value, line, name)

        if k == "REF_FRAME" and value != "ITRF" and not (format == :json and value == "EME2000"),
          do: ParseError.fail(:invalid_value, line, name)

        sections = elem(blocks, n)
        values = Map.get(sections, block, %{})
        put_elem(blocks, n, Map.put(sections, block, Map.put(values, k, value)))
    end
  rescue
    e in ParseError -> ParseError.fail(e.reason, line, name)
  end

  defp unit!(k, nil, _, :xml, line, name) when k in @volume,
    do: ParseError.fail(:invalid_unit, line, name)

  defp unit!(_, nil, _, _, _, _), do: :ok
  defp unit!(k, "km", _, _, _, _) when k in @volume, do: :ok
  defp unit!(k, "m", _, :xml, _, _) when k in @volume, do: :ok

  defp unit!(k, _, _, _, line, name) when k in @volume,
    do: ParseError.fail(:invalid_unit, line, name)

  defp unit!("MAHALANOBIS_DISTANCE", "m", _, _, _, _), do: :ok
  defp unit!("DCP_SENSITIVITY_VECTOR_VELOCITY", "m/sec", _, _, _, _), do: :ok
  defp unit!(_, u, u, _, _, _), do: :ok
  defp unit!(_, _, _, _, line, name), do: ParseError.fail(:invalid_unit, line, name)

  defp parse(k, _, text, u, line) when k in @volume and u != "m" do
    # Scale the decimal before rounding to binary64, including integer mantissas.
    case Regex.run(~r/\A([+-]?\d+)(\.\d+)?(?:[Ee]([+-]?\d+))?\z/, text, capture: :all_but_first) do
      nil ->
        ParseError.fail(:invalid_number, line, k)

      parts ->
        [whole, fraction, exponent | _] = parts ++ ["", ""]
        fraction = if fraction == "", do: ".0", else: fraction
        shift = if exponent == "", do: 3, else: String.to_integer(exponent) + 3

        Value.number!(
          :erlang.binary_to_float(whole <> fraction <> "e" <> Integer.to_string(shift)),
          k,
          line
        )
    end
  rescue
    ArgumentError -> ParseError.fail(:invalid_number, line, k)
  end

  defp parse("OBJECT", _, "OBJECT " <> n, _, _) when n in ["1", "2"], do: "OBJECT" <> n
  defp parse("MANEUVERABLE", _, v, _, _) when v in ["N/A", "n/a"], do: "UNKNOWN"

  defp parse(k, kind, text, _, line) do
    text = if kind in [:text, :epoch], do: :binary.copy(text), else: text
    Value.parse(kind, text, k, "2.0", %{}, line)
  end

  def finish({h, a, b, user}, format, line) do
    if !h[:version], do: ParseError.fail(:missing_keyword, line, version_key(format))
    header = Map.get(h, :header, %{})
    relative = Map.get(h, :relative, %{})
    Common.require_fields(header, Fields.required("2.0", :header), line)
    Common.require_fields(relative, Fields.required("2.0", :relative), line)
    Rules.relative!(relative, "2.0", line, :coordination)
    first = object(a, 1, format, line)
    second = object(b, 2, format, line)
    frames(first, second, format, line)

    %Cdm{
      header: %{Common.header(header, "2.0", [], line) | message_for: header["MESSAGE_FOR"]},
      relative: relative,
      objects: {first, second},
      user_defined: Enum.reverse(user)
    }
  end

  defp version_key(:xml), do: "version"
  defp version_key(:kvn), do: "CCSDS_CDM_VERS"
  defp version_key(_), do: "TRACSS_CDM_VERS"

  defp object(blocks, n, format, line) do
    Builder.object(
      %Builder{version: "2.0", blocks: blocks, comments: Map.get(blocks, :comments, %{})},
      line
    )
  rescue
    e in ParseError -> located(e, n, format)
  end

  defp frames(a, b, format, line) do
    Rules.frames!(a, b, line)
  rescue
    e in ParseError -> located(e, 2, format)
  end

  defp located(e, n, format) when format in [:json, :csv],
    do: ParseError.fail(e.reason, e.line, "SAT#{n}_" <> e.keyword)

  defp located(e, n, _), do: raise(ParseError.locate(e, %{index: n}))
end
