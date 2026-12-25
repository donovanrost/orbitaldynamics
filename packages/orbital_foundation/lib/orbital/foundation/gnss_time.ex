defmodule Orbital.Foundation.GnssTime do
  @moduledoc """
  Full navigation weeks and GLONASS four-year calendar intervals.
  Broadcast ambiguity always requires a reference in the same system.
  """
  alias Orbital.Foundation.{Epoch, Glonass}
  @week 604_800
  @systems [gps: ~D[1980-01-06], galileo: ~D[1999-08-22], beidou: ~D[2006-01-01]]
  @starts Enum.map(@systems, fn {scale, date} ->
            {scale, Date.diff(date, ~D[2000-01-01]) * 86_400 - 43_200}
          end)

  @doc "Full week, whole seconds of week and femtoseconds."
  for {scale, start} <- @starts do
    def week(%Epoch{scale: unquote(scale), seconds: s, femtoseconds: fs})
        when is_integer(s) and s >= unquote(start) and fs in 0..999_999_999_999_999 do
      delta = s - unquote(start)
      {:ok, {div(delta, @week), rem(delta, @week), fs}}
    end
  end

  def week(_), do: {:error, :invalid_gnss_epoch}

  @doc "Builds a coordinate from a full week and numeric seconds of week."
  def from_week(scale, w, sow) when is_float(sow) and sow >= 0 and sow < @week do
    with {:ok, e} <- from_week(scale, w, 0, 0), do: {:ok, Epoch.add(e, sow)}
  end

  def from_week(scale, w, sow), do: from_week(scale, w, sow, 0)

  @doc "Exact full week, integral seconds of week and femtoseconds."
  for {scale, start} <- @starts do
    def from_week(unquote(scale), w, sow, fs)
        when is_integer(w) and w >= 0 and sow in 0..604_799 and fs in 0..999_999_999_999_999,
        do: {:ok, Epoch.new!(unquote(start) + w * @week + sow, fs, unquote(scale))}
  end

  def from_week(_, _, _, _), do: {:error, :invalid_gnss_week}

  @doc "Nearest full week to the reference week, taking the earlier week on ties."
  def resolve_week(scale, wn, bits, %Epoch{scale: scale} = ref)
      when is_integer(wn) and wn >= 0 and
             ((scale == :gps and bits in [10, 13]) or (scale == :galileo and bits === 12) or
                (scale == :beidou and bits === 13)) do
    period = Integer.pow(2, bits)

    with true <- wn < period,
         {:ok, {w, _, _}} <- week(ref),
         first = w - div(period, 2),
         full = first + Integer.mod(wn - first, period),
         true <- full >= 0 do
      {:ok, full}
    else
      _ -> {:error, :invalid_gnss_week}
    end
  end

  def resolve_week(_, _, _, _), do: {:error, :invalid_gnss_week}

  @doc "N4, NT and local clock fields, including an explicit inserted second."
  def glonass_day(value, table \\ nil)

  def glonass_day(%Epoch{} = e, table) do
    with {:ok, g} <- Glonass.from_epoch(e, table), do: day_fields(g)
  end

  def glonass_day(%Glonass{} = g, table) do
    with {:ok, _} <- Glonass.to_utc(g, table), do: day_fields(g)
  end

  def glonass_day(_, _), do: {:error, :invalid_glonass_day}

  defp day_fields(g) do
    {y, m, d, h, min, s, fs} = Glonass.fields(g)

    if y in 1996..2119 do
      n4 = div(y - 1996, 4) + 1
      nt = :calendar.date_to_gregorian_days({y, m, d}) - start(n4) + 1
      {:ok, {n4, nt, h, min, s, fs}}
    else
      {:error, :invalid_glonass_day}
    end
  end

  @doc "Builds a civil GLONASS label from the tuple returned by glonass_day/2."
  def from_glonass_day(day, table \\ nil)

  def from_glonass_day({n4, nt, h, min, s, fs}, table) when n4 in 1..31 and nt in 1..1461 do
    day = start(n4) + nt - 1

    if day < start(n4 + 1) do
      {y, m, d} = :calendar.gregorian_days_to_date(day)
      Glonass.new(y, m, d, h, min, s, fs, table)
    else
      {:error, :invalid_glonass_day}
    end
  end

  def from_glonass_day(_, _), do: {:error, :invalid_glonass_day}

  @doc """
  Resolves NT alone to {N4, NT} by nearest local date, earlier on ties.
  Rejects a nearest candidate outside the transmitted range or past the
  end of its interval instead of substituting a more distant cycle.
  """
  def resolve_glonass_day(nt, ref, table \\ nil)

  def resolve_glonass_day(nt, ref, table) when nt in 1..1461 do
    with {:ok, {n4, current, _, _, _, _}} <- glonass_day(ref, table) do
      today = start(n4) + current - 1
      interval = Enum.min_by((n4 - 1)..(n4 + 1), fn i -> abs(start(i) + nt - 1 - today) end)

      if interval in 1..31 and nt <= start(interval + 1) - start(interval),
        do: {:ok, {interval, nt}},
        else: {:error, :invalid_glonass_day}
    end
  end

  def resolve_glonass_day(_, _, _), do: {:error, :invalid_glonass_day}

  defp start(n4), do: :calendar.date_to_gregorian_days({1996 + 4 * (n4 - 1), 1, 1})
end
