defmodule Orbital.Ccsds.Epoch do
  @moduledoc "CCSDS calendar and ordinal epoch text, expressed in the segment's declared scale."
  alias Orbital.Foundation.{Epoch, LeapSeconds}

  @origin :calendar.datetime_to_gregorian_seconds({{2000, 1, 1}, {12, 0, 0}})

  def parts(<<doy::binary-size(3), "T", clock::binary>>, scale) when scale in ["MET", "MRT"] do
    with d when d >= 0 <- digits(doy),
         {:ok, {sec, frac, false}} <- parts("2000-01-01T" <> clock, "TAI") do
      {:ok, {d * 86_400 + sec + 43_200, frac, false}}
    else
      _ -> {:error, :invalid_epoch}
    end
  end

  def parts(_, scale) when scale in ["MET", "MRT"], do: {:error, :invalid_epoch}

  def parts(text, scale) when is_binary(text) do
    with {:ok, days, clock} <- date(text),
         <<hh::binary-size(2), ":", mm::binary-size(2), ":", ss::binary-size(2), tail::binary>> <-
           clock,
         h when h in 0..23 <- digits(hh),
         m when m in 0..59 <- digits(mm),
         s when s in 0..60 <- digits(ss),
         {:ok, fraction} <- fraction(tail, scale) do
      whole = days * 86_400 + h * 3600 + m * 60 + s - @origin

      if s < 60 or (scale == "UTC" and leap?(whole)) do
        {:ok, {whole, fraction, s == 60}}
      else
        {:error, :invalid_epoch}
      end
    else
      _ -> {:error, :invalid_epoch}
    end
  end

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

  defp leap?(whole) do
    before = LeapSeconds.tai_minus_utc(whole - 1)
    is_integer(before) and LeapSeconds.tai_minus_utc(whole) == before + 1
  end

  defp fractional(""), do: 0.0
  defp fractional(ds), do: String.to_float("0." <> ds)

  def to_epoch(text, scale) do
    with {:ok, s} <- resolve_scale(scale), {:ok, {whole, ds, leap}} <- parts(text, scale) do
      if leap,
        do: {:error, :unrepresentable_utc_leap_second},
        else: {:ok, Epoch.new!(whole + fractional(ds), s)}
    end
  end

  @doc "Formats a Foundation epoch with a fixed number of decimal places (six by default)."
  def format(%Epoch{seconds_since_j2000: seconds, scale: scale}, digits \\ 6)
      when digits in 0..16 do
    whole = floor(seconds)
    base = Integer.pow(10, digits)
    fraction = round((seconds - whole) * base)

    {date, {h, m, s}} =
      :calendar.gregorian_seconds_to_datetime(@origin + whole + div(fraction, base))

    {y, mo, d} = date
    day = :io_lib.format(~c"~4..0B-~2..0B-~2..0BT~2..0B:~2..0B:~2..0B", [y, mo, d, h, m, s])

    tail =
      if digits == 0,
        do: "",
        else: "." <> String.pad_leading(Integer.to_string(rem(fraction, base)), digits, "0")

    IO.iodata_to_binary([day, tail, if(scale == :utc, do: "Z", else: "")])
  end

  def resolve_scale(label) do
    case Epoch.parse_scale(String.downcase(label)) do
      {:ok, _} = ok -> ok
      _ -> {:error, {:unconvertible_time_system, label}}
    end
  end

  def elapsed(text, origin, scale) do
    with {:ok, _} <- resolve_scale(scale),
         {:ok, a} <- parts(text, scale),
         {:ok, b} <- parts(origin, scale),
         {:ok, aw} <- continuous(a, scale),
         {:ok, bw} <- continuous(b, scale) do
      {:ok, decimal_difference(aw - bw, elem(a, 1), elem(b, 1))}
    end
  end

  defp decimal_difference(whole, "", ""), do: whole * 1.0

  defp decimal_difference(whole, a, b) do
    digits = max(byte_size(a), byte_size(b))
    base = Integer.pow(10, digits)

    ticks =
      whole * base + String.to_integer(String.pad_trailing(a, digits, "0")) -
        String.to_integer(String.pad_trailing(b, digits, "0"))

    magnitude = abs(ticks)
    fraction = Integer.to_string(rem(magnitude, base)) |> String.pad_leading(digits, "0")
    sign = if ticks < 0, do: "-", else: ""
    String.to_float(sign <> Integer.to_string(div(magnitude, base)) <> "." <> fraction)
  end

  defp continuous({whole, _, leap}, "UTC") do
    lookup = if leap, do: whole - 1, else: whole

    case LeapSeconds.tai_minus_utc(lookup) do
      n when is_integer(n) ->
        if LeapSeconds.beyond_table?(lookup),
          do: {:error, :utc_beyond_table},
          else: {:ok, whole + n}

      error ->
        error
    end
  end

  defp continuous({whole, _, _}, _), do: {:ok, whole}
end
