defmodule Orbital.Foundation.Utc do
  @moduledoc """
  Civil UTC from 1960, with a modified Julian day, second of day and femtoseconds.
  The inserted second has index 86400. It uses the outgoing offset and rate
  until the TAI instant of the next UTC midnight. A deletion shortens the final minute. Invalid
  inserted and deleted labels return `:invalid_leap_second` and `:nonexistent_utc`.

  Elapsed intervals use TAI. Before 1972 UTC tick rates differ from SI rates,
  so the nearest civil label for a TAI instant can differ by one femtosecond.
  Civil labels round-trip exactly. Pass the same publication handle throughout.
  """
  alias Orbital.Foundation.{CalendarTime, Epoch, LeapSeconds}
  @enforce_keys [:day, :second, :femtoseconds]
  defstruct @enforce_keys
  @start Orbital.Foundation.UtcHistory.start()
  @origin :calendar.date_to_gregorian_days({1858, 11, 17})

  def new(y, m, d, h, min, s, fs \\ 0, table \\ nil) do
    cond do
      not (is_integer(y) and y in 0..9999 and is_integer(m) and is_integer(d) and
             :calendar.valid_date({y, m, d}) and h in 0..23 and min in 0..59 and s in 0..60) ->
        {:error, :invalid_utc}

      s == 60 and {h, min} != {23, 59} ->
        {:error, :invalid_leap_second}

      true ->
        validate(
          %__MODULE__{
            day: :calendar.date_to_gregorian_days({y, m, d}) - @origin,
            second: h * 3600 + min * 60 + s,
            femtoseconds: fs
          },
          table
        )
    end
  end

  def parse(text, table \\ nil) do
    parse_civil(text, "UTC", table)
  end

  @doc false
  def parse_civil(text, scale, table) when scale in ["UTC", "GLONASS"] do
    shift = if scale == "UTC", do: 0, else: Orbital.Foundation.TimeScale.glonass_shift()

    with {:ok, {count, ds, leap}} <- CalendarTime.parts(text, scale, table),
         s = count - shift,
         :ok <- supported(s),
         {:ok, fs} <- CalendarTime.femtoseconds(ds),
         do: {:ok, split(s, fs, leap)}
  end

  defp supported(s) when s < @start, do: {:error, :utc_before_table}
  defp supported(_), do: :ok

  @doc "Format calendar or ordinal UTC with 0–15 decimal places, rounding ties to even."
  def format(utc, opts \\ []) do
    format_civil(utc, :utc, opts)
  end

  @doc false
  def format_civil(utc, scale, opts) do
    table = opts[:leap_seconds]

    with {:ok, u} <- validate(utc, table) do
      CalendarTime.render(count(u), u.femtoseconds, u.second == 86400, scale, opts, table)
    end
  end

  def fields(%__MODULE__{day: day, second: s, femtoseconds: fs}) do
    {y, m, d} = :calendar.gregorian_days_to_date(day + @origin)
    t = min(s, 86399)
    {y, m, d, div(t, 3600), rem(div(t, 60), 60), s - div(t, 60) * 60, fs}
  end

  defp count(u), do: (u.day - 51544) * 86400 - 43200 + u.second

  defp split(s, fs, leap) do
    x = s + 43200 - if(leap, do: 1, else: 0)

    %__MODULE__{
      day: Integer.floor_div(x, 86400) + 51544,
      second: if(leap, do: 86400, else: Integer.mod(x, 86400)),
      femtoseconds: fs
    }
  end

  @doc false
  def validate(u, h) do
    with {:ok, _, _} <- parts(u, h), do: {:ok, u}
  end

  defp parts(%__MODULE__{day: day, second: s, femtoseconds: fs} = u, h)
       when is_integer(day) and s in 0..86400 and fs in 0..999_999_999_999_999,
       do: LeapSeconds.to_tai_parts(count(u), fs, s == 86400, h)

  defp parts(_, _), do: {:error, :invalid_utc}

  def from_epoch(e, h \\ nil)

  def from_epoch(%Epoch{scale: :utc, seconds: s, femtoseconds: f}, h)
      when is_integer(s) and f in 0..999_999_999_999_999,
      do: validate(split(s, f, false), h)

  def from_epoch(_, _), do: {:error, :invalid_epoch}

  def to_epoch(u, h \\ nil) do
    with {:ok, u} <- validate(u, h) do
      if u.second == 86400,
        do: {:error, :unrepresentable_utc_leap_second},
        else: {:ok, Epoch.new!(count(u), u.femtoseconds, :utc)}
    end
  end

  def to_tai(u, h \\ nil) do
    with {:ok, s, f} <- parts(u, h), do: {:ok, Epoch.new!(s, f, :tai)}
  end

  def from_tai(e, h \\ nil)

  def from_tai(%Epoch{scale: :tai, seconds: s, femtoseconds: f}, h)
      when is_integer(s) and f in 0..999_999_999_999_999 do
    with {:ok, u, fs, leap} <- LeapSeconds.from_tai_parts(s, f, h), do: {:ok, split(u, fs, leap)}
  end

  def from_tai(_, _), do: {:error, :invalid_epoch}

  def diff(a, b, h \\ nil) do
    with {:ok, x} <- to_tai(a, h), {:ok, y} <- to_tai(b, h), do: {:ok, Epoch.diff_exact(x, y)}
  end

  def add(u, seconds, fs \\ 0, h \\ nil) do
    with {:ok, t} <- to_tai(u, h), do: from_tai(Epoch.add(t, seconds, fs), h)
  end
end
