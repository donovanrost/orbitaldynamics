defmodule Orbital.Foundation.CalendarTime do
  @moduledoc "Extended calendar and ordinal time codes. Lexical fractions retain arbitrary precision."
  alias Orbital.Foundation.{Epoch, LeapSeconds, UtcHistory}
  @shift Orbital.Foundation.TimeScale.glonass_shift()
  @origin :calendar.datetime_to_gregorian_seconds({{2000, 1, 1}, {12, 0, 0}})
  @modern LeapSeconds.modern_start()
  @start UtcHistory.start()
  def parts(text, scale, table \\ nil)

  def parts(text, scale, table) when is_binary(text) do
    with {:ok, days, clock} <- date(text),
         <<hh::binary-size(2), ":", mm::binary-size(2), ":", ss::binary-size(2), tail::binary>> <-
           clock,
         h when h in 0..23 <- digits(hh),
         m when m in 0..59 <- digits(mm),
         s when s in 0..60 <- digits(ss),
         {:ok, fraction} <- fraction(tail, scale) do
      whole = days * 86_400 + h * 3600 + m * 60 + s - @origin

      cond do
        s == 60 and
            not (m == 59 and ((scale == "UTC" and h == 23) or (scale == "GLONASS" and h == 2))) ->
          {:error, :invalid_leap_second}

        scale in ["UTC", "GLONASS"] ->
          utc = if scale == "UTC", do: whole, else: whole - @shift

          with :ok <- valid(utc, fraction, s == 60, table),
               do: {:ok, {whole, fraction, s == 60}}

        true ->
          {:ok, {whole, fraction, false}}
      end
    else
      _ -> {:error, :invalid_epoch}
    end
  end

  def parts(_, _, _), do: {:error, :invalid_epoch}

  defp date(
         <<year::binary-size(4), "-", month::binary-size(2), "-", day::binary-size(2), "T",
           rest::binary>>
       ) do
    ymd = {digits(year), digits(month), digits(day)}
    if :calendar.valid_date(ymd), do: {:ok, :calendar.date_to_gregorian_days(ymd), rest}
  end

  defp date(<<year::binary-size(4), "-", doy::binary-size(3), "T", rest::binary>>) do
    y = digits(year)
    d = digits(doy)

    if y >= 0 and d >= 1 and d <= if(:calendar.is_leap_year(y), do: 366, else: 365),
      do: {:ok, :calendar.date_to_gregorian_days({y, 1, 1}) + d - 1, rest}
  end

  defp date(_), do: :error

  # Calendar fields are fixed-width ASCII decimal numbers.
  defp digits(<<a, b>>) when a in ?0..?9 and b in ?0..?9, do: (a - ?0) * 10 + b - ?0

  defp digits(<<a, b, c>>) when a in ?0..?9 and b in ?0..?9 and c in ?0..?9,
    do: (a - ?0) * 100 + (b - ?0) * 10 + c - ?0

  defp digits(<<a, b, c, d>>) when a in ?0..?9 and b in ?0..?9 and c in ?0..?9 and d in ?0..?9,
    do: (a - ?0) * 1000 + (b - ?0) * 100 + (c - ?0) * 10 + d - ?0

  defp digits(_), do: -1

  defp fraction("", _), do: {:ok, ""}
  defp fraction("Z", "UTC"), do: {:ok, ""}

  defp fraction("." <> tail, scale) when byte_size(tail) > 0 do
    size = byte_size(tail)

    digits =
      if scale == "UTC" and :binary.last(tail) == ?Z,
        do: binary_part(tail, 0, size - 1),
        else: tail

    if digits != "" and decimal?(digits), do: {:ok, digits}, else: :error
  end

  defp fraction(_, _), do: :error
  defp decimal?(""), do: true
  defp decimal?(<<d, rest::binary>>) when d in ?0..?9, do: decimal?(rest)
  defp decimal?(_), do: false

  # Historical element sets use UTC count labels even before the UTC model.
  # Only civil values and physical conversion require a known offset.
  defp valid(s, _, false, _) when s < @start, do: :ok
  defp valid(s, _, true, _) when s <= @start, do: {:error, :invalid_leap_second}

  defp valid(s, _, false, nil) when s >= @modern do
    with n when is_integer(n) <- LeapSeconds.tai_minus_utc(s), do: :ok
  end

  defp valid(s, ds, leap, h) do
    f = if s <= @modern, do: fraction_fs(binary_part(ds, 0, min(15, byte_size(ds)))), else: 0
    with {:ok, _, _} <- LeapSeconds.to_tai_parts(s, f, leap, h), do: :ok
  end

  def femtoseconds(ds) when byte_size(ds) <= 15, do: {:ok, fraction_fs(ds)}

  def femtoseconds(<<ds::binary-size(15), tail::binary>>) do
    if String.trim_trailing(tail, "0") == "",
      do: {:ok, fraction_fs(ds)},
      else: {:error, :excess_epoch_precision}
  end

  defp fraction_fs(""), do: 0
  defp fraction_fs(ds), do: String.to_integer(ds) * Integer.pow(10, 15 - byte_size(ds))

  def ordering_key({s, ds, leap}), do: {s, not leap, String.trim_trailing(ds, "0")}

  def parse(text, scale) do
    with true <- scale in Epoch.scales(),
         {:ok, {s, ds, leap}} <- parts(text, String.upcase(Atom.to_string(scale))),
         {:ok, fs} <- femtoseconds(ds) do
      if leap,
        do: {:error, :unrepresentable_utc_leap_second},
        else: {:ok, Epoch.new!(s, fs, scale)}
    else
      false -> {:error, :invalid_time_scale}
      error -> error
    end
  end

  def format(%Epoch{seconds: s, femtoseconds: f, scale: scale}, opts \\ []) do
    h = opts[:leap_seconds]

    count = if scale == :glonass, do: s - @shift, else: s

    with :ok <- if(scale in [:utc, :glonass], do: validate_count(count, f, h), else: :ok),
         do: render(count, f, false, scale, opts, h)
  end

  defp validate_count(s, _, _) when s < @start, do: :ok

  defp validate_count(s, f, h) do
    with {:ok, _, _} <- LeapSeconds.to_tai_parts(s, f, false, h), do: :ok
  end

  @doc false
  def render(s, f, leap, scale, opts, h) do
    digits = opts[:precision] || precision(f, 15)
    style = opts[:style] || :calendar

    if digits in 0..15 and style in [:calendar, :ordinal] do
      unit = Integer.pow(10, 15 - digits)
      q = div(f, unit)
      twice = 2 * rem(f, unit)
      parity = if digits == 0, do: s, else: q
      rounded = if twice > unit or (twice == unit and rem(parity, 2) != 0), do: q + 1, else: q
      {whole, extra, n} = carry(s, leap, rounded, unit, scale in [:utc, :glonass], h)
      whole = if scale == :glonass, do: whole + @shift, else: whole

      {date, {hh, mm, ss}} =
        :calendar.gregorian_seconds_to_datetime(@origin + whole - if(extra, do: 1, else: 0))

      {y, m, d} = date

      day =
        case style do
          :calendar ->
            [pad(m, 2), "-", pad(d, 2)]

          :ordinal ->
            pad(
              :calendar.date_to_gregorian_days(date) - :calendar.date_to_gregorian_days({y, 1, 1}) +
                1,
              3
            )
        end

      tail = if digits == 0, do: "", else: [".", pad(n, digits)]

      {:ok,
       IO.iodata_to_binary([
         pad(y, 4),
         "-",
         day,
         "T",
         pad(hh, 2),
         ":",
         pad(mm, 2),
         ":",
         pad(if(extra, do: 60, else: ss), 2),
         tail,
         if(scale == :utc, do: "Z", else: "")
       ])}
    else
      {:error, :invalid_calendar_format}
    end
  end

  defp pad(n, width), do: String.pad_leading(Integer.to_string(n), width, "0")
  defp precision(f, n) when n > 6 and rem(f, 10) == 0, do: precision(div(f, 10), n - 1)
  defp precision(_, n), do: n

  defp carry(s, leap, n, unit, utc, h) do
    cond do
      n * unit == 1_000_000_000_000_000 ->
        cond do
          leap ->
            {s, false, 0}

          not utc ->
            {s + 1, false, 0}

          match?({:ok, _, _}, LeapSeconds.to_tai_parts(s + 1, 0, true, h)) ->
            {s + 1, true, 0}

          LeapSeconds.to_tai_parts(s + 1, 0, false, h) == {:error, :nonexistent_utc} ->
            {s + 2, false, 0}

          true ->
            {s + 1, false, 0}
        end

      utc and (leap or (s >= @start and s < @modern)) and
          not match?({:ok, _, _}, LeapSeconds.to_tai_parts(s, n * unit, leap, h)) ->
        {if(leap, do: s, else: s + 1), false, 0}

      true ->
        {s, leap, n}
    end
  end

  @doc "Converts validated UTC or GLONASS decimal parts to TAI."
  def tai_decimal({s, ds, leap}, "GLONASS"), do: tai_decimal({s - @shift, ds, leap})
  def tai_decimal(parts, "UTC"), do: tai_decimal(parts)

  @doc "TAI seconds and decimal fraction for a validated UTC label within publication validity."
  def tai_decimal({s, ds, leap}) do
    lookup = if leap, do: s - 1, else: s

    cond do
      lookup < @start ->
        {:error, :utc_before_table}

      LeapSeconds.beyond_table?(lookup) ->
        {:error, :utc_beyond_table}

      lookup >= @modern ->
        {:ok, {s + LeapSeconds.tai_minus_utc(lookup), ds}}

      true ->
        {u, n, r, _, _} = UtcHistory.segment(lookup)
        base = Integer.pow(10, byte_size(ds))
        ticks = (n + (s - u) * r) * base + String.to_integer("0" <> ds) * (1_000_000_000 + r)
        den = base * 1_000_000_000

        {:ok,
         {s + div(ticks, den),
          pad(rem(ticks, den), byte_size(ds) + 9) |> String.trim_trailing("0")}}
    end
  end
end
