defmodule Orbital.Ccsds.Adm.Attitude do
  @moduledoc "Convention-resolved attitude samples, retaining both source frame labels."
  alias Orbital.Ccsds.{Adm.Fields, ParseError}
  alias Orbital.Foundation.{Quaternion, Vector3}
  @rad :math.pi() / 180
  @orbit ~w(LVLH RTN QSW TNW NTW RSW EQW_INERTIAL LVLH_INERTIAL LVLH_ROTATING NSW_INERTIAL NSW_ROTATING NTW_INERTIAL NTW_ROTATING PQW_INERTIAL RSW_INERTIAL RSW_ROTATING SEZ_INERTIAL SEZ_ROTATING TNW_INERTIAL TNW_ROTATING VNC_INERTIAL VNC_ROTATING)
  @celestial ~w(ITRF-93 ITRF-97 TOD TEME MOD ALIGN_CB ALIGN_EARTH B1950 CIRS EFG EME2000 FIXED_CB FIXED_EARTH GCRF GTOD ICRF INERTIAL_CB ITRF J2000 J2000A J2000_ECLIPTIC MOD_CB MOD_EARTH MOD_MOON MOE_CB MOE_EARTH MOON_ME MOON_MEIAUE TEMEOFDATE TEMEOFEPOCH TIRS TOD_CB TOD_EARTH TOD_MOON TOE_CB TOE_EARTH TOE_MOON TRUE_ECLIPTIC UVW_GO_INERTIAL WGS84)
  def classify(label) when label in @orbit, do: :orbit_relative
  def classify(label) when label in @celestial, do: :celestial

  def classify(label) when is_binary(label) do
    cond do
      Regex.match?(
        ~r/^(?:ACC|ACTUATOR|AST|CSS|DSS|ESA|GYRO_FRAME|IMU_FRAME|INSTRUMENT|MTA|RW|SA|SC_BODY|SENSOR|STARTRACKER|TAM)_[A-Za-z0-9]+$/,
        label
      ) ->
        :spacecraft_body

      Regex.match?(~r/^(?:(?:ITRF|DTRF)[0-9]{4}|(?:ICRF|GCRF)[0-9]+|MOON_PA[0-9]+)$/, label) ->
        :celestial

      true ->
        :unknown
    end
  end

  def classify(_), do: :unknown

  def aem(s) do
    m = s.metadata
    config = config(m)

    rows =
      Enum.map(s.samples, fn row ->
        [epoch | values] = Tuple.to_list(row)
        {q, r} = sample(config, values)
        {epoch, q, r}
      end)

    {:ok,
     Map.merge(endpoints(config), %{
       time_system: m["TIME_SYSTEM"],
       span: {m["START_TIME"], m["STOP_TIME"]},
       useable_span: {m["USEABLE_START_TIME"], m["USEABLE_STOP_TIME"]},
       interpolation_method: m["INTERPOLATION_METHOD"],
       interpolation_degree: m["INTERPOLATION_DEGREE"],
       samples: rows
     })}
  rescue
    e in ParseError -> {:error, e}
  end

  def acm(block, scale) do
    f = block.fields
    type = String.upcase(f["ATT_TYPE"])
    rate = String.upcase(f["RATE_TYPE"] || "NONE")

    cond do
      type not in ~w(QUATERNION EULER_ANGLES DCM) ->
        {:error, :unsupported_attitude_type}

      (rate == "Q_DOT" and type != "QUATERNION") or
          (rate == "EULER_RATE" and type != "EULER_ANGLES") ->
        # Derivatives need the transmitted quaternion sign or Euler branch.
        {:error, :unsupported_derivative_pairing}

      true ->
        base = if type == "EULER_ANGLES", do: "EULER_ANGLE", else: type

        suffix =
          case rate do
            "NONE" -> ""
            "ANGVEL" -> "/ANGVEL"
            "GYRO_BIAS" -> "/GYRO_BIAS"
            _ -> "/DERIVATIVE"
          end

        c =
          config(
            Map.merge(f, %{"ATTITUDE_TYPE" => base <> suffix, "ANGVEL_FRAME" => "REF_FRAME_B"})
          )

        rows =
          Enum.map(block.rows, fn row ->
            [tag | values] = Tuple.to_list(row)
            {q, r} = sample(c, values)
            {tag, q, r}
          end)

        {:ok, Map.merge(endpoints(c), %{time_system: scale, samples: rows})}
    end
  rescue
    e in ParseError -> {:error, e}
  end

  def apm(s) do
    {:ok,
     %{
       epoch: s.epoch,
       time_system: s.metadata["TIME_SYSTEM"],
       blocks: Enum.map(s.blocks, &block_view/1)
     }}
  rescue
    e in ParseError -> {:error, e}
  end

  defp block_view(%{type: type} = block) when type in ~w(INERTIA MAN), do: block

  defp block_view(block) do
    m = Map.new(block.fields)
    prefix = if block.type == "QUAT", do: "Q", else: block.type
    a = m["REF_FRAME_A"] || m[prefix <> "_FRAME_A"]
    b = m["REF_FRAME_B"] || m[prefix <> "_FRAME_B"]
    nums = for {_, v} <- block.fields, is_number(v), do: v

    first =
      Enum.find_value(block.fields, fn {k, v} ->
        if is_number(v), do: (k == "QC" && :first) || :last
      end)

    type =
      case block.type do
        "QUAT" when length(nums) == 8 ->
          "QUATERNION/DERIVATIVE"

        "QUAT" ->
          "QUATERNION"

        "ANGVEL" ->
          "ANGVEL"

        "EULER" ->
          cond do
            Enum.any?(block.fields, fn {k, _} -> String.ends_with?(k, "_RATE") end) ->
              "EULER_ANGLE/RATE"

            m["ANGLE_1_DOT"] ->
              "EULER_ANGLE/DERIVATIVE"

            true ->
              "EULER_ANGLE"
          end

        "SPIN" ->
          cond do
            m["NUTATION"] -> "SPIN/NUTATION"
            m["MOMENTUM_ALPHA"] -> "SPIN/NUTATION_MOM"
            true -> "SPIN"
          end
      end

    c = %{
      type: type,
      a: a,
      b: b,
      reverse: m[prefix <> "_DIR"] == "B2A",
      first: first == :first,
      seq: Fields.axes(m["EULER_ROT_SEQ"]) |> Enum.join(),
      rate_frame: rate_frame(m["ANGVEL_FRAME"], a, b)
    }

    {q, r} =
      case {type, nums} do
        {"ANGVEL", [x, y, z]} ->
          {nil, {:reported, c.rate_frame, {x, y, z}}}

        {"EULER_ANGLE/RATE", _}
        when not is_map_key(m, "X_ANGLE") and not is_map_key(m, "Y_ANGLE") and
               not is_map_key(m, "Z_ANGLE") ->
          {nil, :ambiguous}

        _ ->
          sample(c, nums)
      end

    Map.merge(endpoints(c), %{type: block.type, q_b_to_a: q, rate: r, block: block})
  end

  defp endpoints(c),
    do: %{frame_a: c.a, frame_b: c.b, frame_a_class: classify(c.a), frame_b_class: classify(c.b)}

  defp config(m),
    do: %{
      a: m["REF_FRAME_A"],
      b: m["REF_FRAME_B"],
      type: m["ATTITUDE_TYPE"],
      reverse: m["ATTITUDE_DIR"] == "B2A",
      first: m["QUATERNION_TYPE"] == "FIRST",
      seq: Enum.join(Fields.axes(m["EULER_ROT_SEQ"])),
      rate_frame: rate_frame(m["ANGVEL_FRAME"], m["REF_FRAME_A"], m["REF_FRAME_B"])
    }

  defp rate_frame("REF_FRAME_A", a, _), do: a
  defp rate_frame("REF_FRAME_B", _, b), do: b
  defp rate_frame(nil, _, _), do: :unspecified
  defp rate_frame(frame, _, _), do: frame

  defp sample(c, values) do
    {raw, rate} = orientation(c, values)
    q = if c.reverse, do: Quaternion.inverse(raw), else: raw

    r =
      case rate do
        {:source, vec} ->
          w = if c.reverse, do: Vector3.scale(Quaternion.rotate(q, vec), -1), else: vec
          {:derived, c.a, w}

        other ->
          other
      end

    {q, r}
  end

  # B4 lists the columns of M_BA. Its rows are the B axes expressed in A.
  defp orientation(%{type: "DCM" <> suffix} = config, [a, b, c, d, e, f, g, h, i | tail]) do
    x = {a, b, c}
    y = {d, e, f}
    z = {g, h, i}

    unless Enum.all?([a, b, c, d, e, f, g, h, i], &(abs(&1) <= 1.001)) and
             Enum.all?([x, y, z], &(abs(Vector3.dot(&1, &1) - 1) <= 0.001)) and
             Enum.all?([{x, y}, {x, z}, {y, z}], fn {u, v} -> abs(Vector3.dot(u, v)) <= 0.001 end) and
             Vector3.dot(Vector3.cross(x, y), z) > 0,
           do: ParseError.fail(:invalid_dcm, nil, "attLine")

    {Quaternion.from_axes({a, d, g}, {b, e, h}, {c, f, i}), direct(suffix, tail, config)}
  end

  defp orientation(%{type: "QUATERNION" <> suffix} = c, [a, b, d, e | tail]) do
    {w, x, y, z} = order(c.first, a, b, d, e)
    # Check the largest component first to keep malformed finite inputs from overflowing the norm.
    if max(max(abs(w), abs(x)), max(abs(y), abs(z))) > 1.001,
      do: ParseError.fail(:invalid_norm, nil, "quaternion")

    n = :math.sqrt(w * w + x * x + y * y + z * z)
    if abs(n - 1) > 0.001, do: ParseError.fail(:invalid_norm, nil, "quaternion")
    q = {w / n, x / n, y / n, z / n}

    rate =
      case {suffix, tail} do
        {"/DERIVATIVE", [da, db, dd, de]} ->
          {dw, dx, dy, dz} = order(c.first, da, db, dd, de)
          # Spatial angular velocity is twice the vector part of qdot * conjugate(q) / |q|².
          u = {x, y, z}
          du = {dx, dy, dz}

          vec =
            Vector3.add(
              Vector3.subtract(Vector3.scale(du, w), Vector3.scale(u, dw)),
              Vector3.cross(u, du)
            )

          {:source, Vector3.scale(vec, 2 / (@rad * n * n))}

        _ ->
          direct(suffix, tail, c)
      end

    {q, rate}
  end

  defp orientation(%{type: "EULER_ANGLE" <> suffix, seq: <<i, j, k>>} = c, [a, b, d | tail]) do
    q = Quaternion.from_euler(c.seq, {a, b, d})

    rate =
      case {suffix, tail} do
        {"/DERIVATIVE", [da, db, dd]} ->
          qi = Quaternion.increment(Vector3.scale(axis(i), a))
          qij = Quaternion.multiply(qi, Quaternion.increment(Vector3.scale(axis(j), b)))

          {:source,
           Vector3.add(
             Vector3.add(
               Vector3.scale(axis(i), da),
               Quaternion.rotate(qi, Vector3.scale(axis(j), db))
             ),
             Quaternion.rotate(qij, Vector3.scale(axis(k), dd))
           )}

        _ ->
          direct(suffix, tail, c)
      end

    {q, rate}
  end

  defp orientation(%{type: "SPIN" <> suffix}, [alpha, delta, angle, speed | tail]) do
    q = Quaternion.from_euler("ZXZ", {alpha + 90, 90 - delta, angle})
    spin = Quaternion.rotate(q, {0, 0, speed})

    precession =
      case {suffix, tail} do
        {"", []} ->
          {0, 0, 0}

        {"/NUTATION", [theta, period, phase]} when period > 0 ->
          local = direction(-phase, 90 - theta)
          Vector3.scale(Quaternion.rotate(q, local), 360 / period)

        {"/NUTATION_MOM", [ra, dec, vel]} ->
          Vector3.scale(direction(ra, dec), vel)

        _ ->
          ParseError.fail(:invalid_value, nil, "NUTATION_PER")
      end

    {q, {:source, Vector3.add(spin, precession)}}
  end

  defp direct("/GYRO_BIAS", [x, y, z], _), do: {:gyro_bias, {x, y, z}}
  defp direct("", [], _), do: :unavailable
  defp direct("/RATE", _, _), do: :ambiguous
  defp direct("/ANGVEL", [x, y, z], c), do: {:reported, c.rate_frame, {x, y, z}}
  defp order(true, w, x, y, z), do: {w, x, y, z}
  defp order(false, x, y, z, w), do: {w, x, y, z}
  defp axis(?X), do: {1, 0, 0}
  defp axis(?Y), do: {0, 1, 0}
  defp axis(?Z), do: {0, 0, 1}

  defp direction(ra, dec),
    do:
      {:math.cos(dec * @rad) * :math.cos(ra * @rad), :math.cos(dec * @rad) * :math.sin(ra * @rad),
       :math.sin(dec * @rad)}
end
