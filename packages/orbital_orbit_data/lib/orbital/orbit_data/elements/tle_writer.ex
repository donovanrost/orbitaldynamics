defmodule Orbital.OrbitData.Tle.Writer do
  @moduledoc false
  alias Orbital.OrbitData.{EncodeError, Tle}
  alias Orbital.Foundation.{Epoch, Frame}

  def options(opts) do
    o =
      Keyword.validate!(opts,
        catalog_number: :decimal,
        missing: :error,
        name_line: :plain,
        name_width: nil
      )
      |> Map.new()

    unless o.catalog_number in [:decimal, :alpha5] and o.missing in [:error, :zero] and
             o.name_line in [:plain, :zero, :none] and
             (is_nil(o.name_width) or (is_integer(o.name_width) and o.name_width > 0)),
           do: raise(ArgumentError, "invalid TLE encoding options")

    o
  end

  def encode(e, options) do
    unless e.ephemeris_type in [0, 2] and is_map_key(e, :bstar),
      do: fail(:ephemeris_type, e.ephemeris_type, :unsupported_ephemeris_type)

    unless e.frame == Frame.teme(), do: fail(:frame, e.frame, :unsupported_frame)

    case e.epoch do
      %Epoch{scale: :utc, seconds: s, femtoseconds: fs}
      when is_integer(s) and fs in 0..999_999_999_999_999 ->
        row(e, s, fs, options)

      _ ->
        fail(:epoch, e.epoch, :invalid_epoch)
    end
  catch
    %EncodeError{} = error -> {:error, error}
  end

  def row(e, s, fs, o) do
    id = catalog(e.catalog_number, o.catalog_number)
    class = e.classification
    unless class in ["U", "C", "S"], do: fail(:classification, class, :invalid_value)

    unless e.ephemeris_type in [0, 2],
      do: fail(:ephemeris_type, e.ephemeris_type, :unsupported_ephemeris_type)

    set =
      if is_nil(e.element_set_number),
        do: "    ",
        else: uint(e.element_set_number, 4, 9999, :element_set_number)

    dot = required(e.mean_motion_dot_over_2, o, :mean_motion_dot_over_2)
    ddot = required(e.mean_motion_ddot_over_6, o, :mean_motion_ddot_over_6)
    rev = required(e.revolution_number, o, :revolution_number)

    a =
      <<"1 ", id::binary, class::binary, " ", designator(e.international_designator)::binary, " ",
        epoch(s, fs)::binary, " ", derivative(dot)::binary, " ",
        compact(ddot, :mean_motion_ddot_over_6)::binary, " ", compact(e.bstar, :bstar)::binary,
        " ", ?0 + e.ephemeris_type, " ", set::binary>>

    b =
      <<"2 ", id::binary, " ", angle(e.inclination_deg, 180, :inclination_deg)::binary, " ",
        angle(e.raan_deg, 360, :raan_deg)::binary, " ", eccentricity(e.eccentricity)::binary, " ",
        angle(e.argument_of_perigee_deg, 360, :argument_of_perigee_deg)::binary, " ",
        angle(e.mean_anomaly_deg, 360, :mean_anomaly_deg)::binary, " ",
        motion(e.mean_motion_rev_per_day)::binary,
        uint(rev, 5, 99999, :revolution_number)::binary>>

    {:ok,
     <<name(e.object_name, o)::binary, a::binary, ?0 + Tle.checksum(a), 10, b::binary,
       ?0 + Tle.checksum(b), 10>>}
  catch
    %EncodeError{} = error -> {:error, error}
  end

  defp required(nil, %{missing: :zero}, _), do: 0
  defp required(nil, _, field), do: fail(field, nil, :missing)
  defp required(x, _, _), do: x

  defp name(nil, _), do: ""
  defp name(_, %{name_line: :none}), do: ""

  defp name(x, o) do
    unless is_binary(x) and x != "" and printable(x) and String.trim(x) == x and
             (is_nil(o.name_width) or byte_size(x) <= o.name_width),
           do: fail(:object_name, x, :invalid_name)

    padded = if o.name_width, do: x <> :binary.copy(" ", o.name_width - byte_size(x)), else: x

    cond do
      o.name_line == :zero ->
        "0 " <> padded <> "\n"

      String.starts_with?(padded, ["#", "0 ", "1 ", "2 "]) or
          (byte_size(padded) >= 68 and :binary.first(padded) in [?1, ?2]) ->
        fail(:object_name, x, :invalid_name)

      true ->
        padded <> "\n"
    end
  end

  defp printable(""), do: true
  defp printable(<<c, r::binary>>) when c in 32..126, do: printable(r)
  defp printable(_), do: false

  defp catalog(n, _) when n in 0..99999, do: pad(n, 5)

  defp catalog(n, :alpha5) when n in 100_000..339_999,
    do:
      <<:binary.at("ABCDEFGHJKLMNPQRSTUVWXYZ", div(n, 10000) - 10),
        pad(rem(n, 10000), 4)::binary>>

  defp catalog(n, _) when n in 100_000..339_999, do: fail(:catalog_number, n, :requires_alpha5)
  defp catalog(n, _), do: fail(:catalog_number, n, :out_of_range)

  defp designator(nil), do: "        "

  defp designator(<<y::binary-size(4), ?-, launch::binary-size(3), piece::binary>> = x)
       when byte_size(piece) in 1..3 do
    unless digits(y) and digits(launch) and letters(piece),
      do: fail(:international_designator, x, :invalid_designator)

    unless y >= "1957" and y <= "2056", do: fail(:international_designator, x, :out_of_window)
    binary_part(y, 2, 2) <> launch <> binary_part(piece <> "  ", 0, 3)
  end

  defp designator(x), do: fail(:international_designator, x, :invalid_designator)
  defp digits(""), do: true
  defp digits(<<x, r::binary>>) when x in ?0..?9, do: digits(r)
  defp digits(_), do: false
  defp letters(""), do: true
  defp letters(<<x, r::binary>>) when x in ?A..?Z, do: letters(r)
  defp letters(_), do: false

  @origin :calendar.date_to_gregorian_days({2000, 1, 1})
  @first :calendar.date_to_gregorian_days({1957, 1, 1})
  @last :calendar.date_to_gregorian_days({2057, 1, 1}) - 1
  defp epoch(s, fs) do
    days = Integer.floor_div(s + 43200, 86400) + @origin
    # 27 seconds contain exactly 31250 ticks, an even number.
    seconds = Integer.mod(s + 43200, 86400)

    ticks =
      div(seconds, 27) * 31250 +
        nearest(rem(seconds, 27) * 1_000_000_000_000_000 + fs, 864_000_000_000)

    day = days + div(ticks, 100_000_000)
    unless days >= @first and day <= @last, do: fail(:epoch, {s, fs}, :out_of_window)
    {y, _, _} = :calendar.gregorian_days_to_date(day)
    doy = day - :calendar.date_to_gregorian_days({y, 1, 1}) + 1
    pad(rem(y, 100), 2) <> pad(doy, 3) <> "." <> pad(rem(ticks, 100_000_000), 8)
  end

  defp uint(n, w, max, _) when is_integer(n) and n >= 0 and n <= max, do: pad(n, w, 32)
  defp uint(n, _, _, key), do: fail(key, n, :overflow)

  defp angle(x, max, _) when is_number(x) and x >= 0 and x <= max,
    do: decimal(scaled(x, 10000), 4)

  defp angle(x, _, key), do: fail(key, x, :out_of_range)

  defp eccentricity(x) do
    unless is_number(x) and x >= 0 and x <= 1, do: fail(:eccentricity, x, :out_of_range)
    n = scaled(x, 10_000_000)
    if n >= 10_000_000, do: fail(:eccentricity, x, :overflow)
    pad(n, 7)
  end

  defp motion(x) do
    unless is_number(x) and x > 0, do: fail(:mean_motion_rev_per_day, x, :out_of_range)
    if x >= 100, do: fail(:mean_motion_rev_per_day, x, :overflow)
    n = scaled(x, 100_000_000)
    if n == 0, do: fail(:mean_motion_rev_per_day, x, :out_of_range)
    if n >= 10_000_000_000, do: fail(:mean_motion_rev_per_day, x, :overflow)
    decimal(n, 8)
  end

  defp derivative(x) do
    unless is_number(x) and abs(x) < 1, do: fail(:mean_motion_dot_over_2, x, :overflow)
    n = scaled(abs(x), 100_000_000)
    if n >= 100_000_000, do: fail(:mean_motion_dot_over_2, x, :overflow)
    <<sign(x, n), ?., pad(n, 8)::binary>>
  end

  defp sign(x, n) when x < 0 and n > 0, do: ?-
  defp sign(_, _), do: 32

  defp compact(x, key) do
    unless is_number(x) and abs(x) < 1_000_000_000, do: fail(key, x, :overflow)
    {m, e} = mantissa(abs(x))

    cond do
      m == 0 -> " 00000+0"
      m == 100_000 and e == 9 -> fail(key, x, :overflow)
      m == 100_000 -> scientific(x, 10000, e + 1)
      true -> scientific(x, m, e)
    end
  end

  defp scientific(x, m, e),
    do: <<sign(x, m), pad(m, 5)::binary, if(e < 0, do: ?-, else: ?+), ?0 + abs(e)>>

  # Pick a decimal bin without log10 error at powers of ten.
  for e <- -9..9 do
    limit = :math.pow(10, e)
    mult = Integer.pow(10, max(5 - e, 0))
    divisor = Integer.pow(10, max(e - 5, 0))

    defp mantissa(x) when x < unquote(limit),
      do: {scaled(x, unquote(mult), unquote(divisor)), unquote(e)}
  end

  defp scaled(x, m, d \\ 1)
  defp scaled(x, m, d) when is_integer(x), do: nearest(x * m, d)

  defp scaled(x, m, d) do
    # Exactly one floating operation. A grid midpoint is itself representable,
    # so only products landing exactly on a midpoint need the original ratio.
    y = if d == 1, do: x * m, else: x / d
    i = trunc(y)

    if y - i == 0.5 do
      {num, den} = Float.ratio(x)
      nearest(num * m, den * d)
    else
      round(y)
    end
  end

  defp nearest(n, d) do
    i = div(n, d)
    r = rem(n, d) * 2
    if r > d or (r == d and rem(i, 2) == 1), do: i + 1, else: i
  end

  # Emit each known width directly. Decimal points and leading spaces are
  # fixed by the column layout, so no intermediate decimal strings are needed.
  for {width, places, fill} <- [
        {2, 0, ?0},
        {3, 0, ?0},
        {4, 0, ?0},
        {5, 0, ?0},
        {7, 0, ?0},
        {8, 0, ?0},
        {4, 0, 32},
        {5, 0, 32},
        {3, 4, 32},
        {2, 8, 32}
      ] do
    digits =
      for power <- (width + places - 1)..0//-1 do
        divisor = Integer.pow(10, power)
        digit = quote(do: ?0 + rem(div(var!(n), unquote(divisor)), 10))

        if fill == 32 and power > places,
          do: quote(do: if(var!(n) < unquote(divisor), do: 32, else: unquote(digit))),
          else: digit
      end

    if places == 0 do
      if fill == ?0 do
        defp pad(n, unquote(width)), do: <<unquote_splicing(digits)>>
      else
        defp pad(n, unquote(width), 32), do: <<unquote_splicing(digits)>>
      end
    else
      defp decimal(n, unquote(places)),
        do: <<unquote_splicing(List.insert_at(digits, width, ?.))>>
    end
  end

  @positions %{
    object_name: {0, 1..1},
    catalog_number: {1, 3..7},
    classification: {1, 8..8},
    international_designator: {1, 10..17},
    epoch: {1, 19..32},
    mean_motion_dot_over_2: {1, 34..43},
    mean_motion_ddot_over_6: {1, 45..52},
    bstar: {1, 54..61},
    ephemeris_type: {1, 63..63},
    element_set_number: {1, 65..68},
    frame: {2, 9..51},
    inclination_deg: {2, 9..16},
    raan_deg: {2, 18..25},
    eccentricity: {2, 27..33},
    argument_of_perigee_deg: {2, 35..42},
    mean_anomaly_deg: {2, 44..51},
    mean_motion_rev_per_day: {2, 53..63},
    revolution_number: {2, 64..68}
  }
  defp fail(field, value, reason) do
    {line, columns} = Map.fetch!(@positions, field)
    throw(%EncodeError{field: field, line: line, columns: columns, value: value, reason: reason})
  end
end
