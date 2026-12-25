defmodule Orbital.Ccsds.Epoch do
  @moduledoc "CCSDS calendar and ordinal epoch text, expressed in the segment's declared scale."
  alias Orbital.Foundation.{CalendarTime, Epoch, LeapSeconds, Utc}

  def parts(<<doy::binary-size(3), "T", clock::binary>>, scale) when scale in ["MET", "MRT"] do
    with d when d >= 0 <- digits(doy),
         {:ok, {sec, frac, false}} <- parts("2000-01-01T" <> clock, "TAI") do
      {:ok, {d * 86_400 + sec + 43_200, frac, false}}
    else
      _ -> {:error, :invalid_epoch}
    end
  end

  def parts(_, scale) when scale in ["MET", "MRT"], do: {:error, :invalid_epoch}

  def parts(text, scale) do
    case CalendarTime.parts(text, scale) do
      {:error, :invalid_leap_second} -> {:error, :invalid_epoch}
      other -> other
    end
  end

  defp digits(<<a, b, c>>) when a in ?0..?9 and b in ?0..?9 and c in ?0..?9,
    do: (a - ?0) * 100 + (b - ?0) * 10 + c - ?0

  defp digits(_), do: -1

  def to_epoch(text, scale) do
    with {:ok, s} <- resolve_scale(scale), do: CalendarTime.parse(text, s)
  end

  def to_tai(text) do
    with {:ok, u} <- Utc.parse(text),
         {:ok, tai} <- Utc.to_tai(u) do
      if tai.seconds >=
           LeapSeconds.expiry(nil) + LeapSeconds.tai_minus_utc(LeapSeconds.expiry(nil)),
         do: {:error, :utc_beyond_table},
         else: {:ok, tai}
    end
  end

  @doc "Format a count label. Raises ArgumentError for a deleted UTC count or invalid precision."
  def format(epoch, digits \\ nil) do
    case CalendarTime.format(epoch, precision: digits) do
      {:ok, text} -> text
      {:error, reason} -> raise ArgumentError, "cannot format epoch: #{inspect(reason)}"
    end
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
         {:ok, {aw, af}} <- continuous(a, scale),
         {:ok, {bw, bf}} <- continuous(b, scale) do
      {:ok, decimal_difference(aw - bw, af, bf)}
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

  defp continuous(parts, scale) when scale in ["UTC", "GLONASS"],
    do: CalendarTime.tai_decimal(parts, scale)

  defp continuous({whole, ds, _}, _), do: {:ok, {whole, ds}}
end
