defmodule Orbital.Foundation.Glonass do
  @moduledoc """
  Civil GLONASS system time. The underlying UTC label preserves 02:59:60
  without aliasing 03:00:00. Use the same leap publication throughout.
  """
  alias Orbital.Foundation.{Epoch, TimeScale, Utc}
  @shift TimeScale.glonass_shift()
  @enforce_keys [:utc]
  defstruct @enforce_keys

  def new(y, m, d, hour, minute, second, fs \\ 0, table \\ nil) do
    if is_integer(y) and y in 1..9999 and is_integer(m) and is_integer(d) and
         :calendar.valid_date({y, m, d}) and hour in 0..23 do
      {y, m, d} = shift_date({y, m, d}, if(hour < 3, do: -1, else: 0))
      wrap(Utc.new(y, m, d, Integer.mod(hour - 3, 24), minute, second, fs, table))
    else
      {:error, :invalid_glonass}
    end
  end

  def fields(%__MODULE__{utc: u}) do
    {y, m, d, h, min, s, f} = Utc.fields(u)
    {y, m, d} = shift_date({y, m, d}, if(h >= 21, do: 1, else: 0))
    {y, m, d, rem(h + 3, 24), min, s, f}
  end

  defp shift_date(date, 0), do: date

  defp shift_date(date, n),
    do: :calendar.gregorian_days_to_date(:calendar.date_to_gregorian_days(date) + n)

  def parse(text, table \\ nil), do: wrap(Utc.parse_civil(text, "GLONASS", table))
  def format(%__MODULE__{utc: u}, opts \\ []), do: Utc.format_civil(u, :glonass, opts)
  def from_utc(u, table \\ nil), do: wrap(Utc.validate(u, table))
  def to_utc(%__MODULE__{utc: u}, table \\ nil), do: Utc.validate(u, table)
  def from_tai(t, table \\ nil), do: wrap(Utc.from_tai(t, table))
  def to_tai(%__MODULE__{utc: u}, table \\ nil), do: Utc.to_tai(u, table)
  def from_epoch(e, table \\ nil)

  def from_epoch(%Epoch{scale: :glonass, seconds: s} = e, table) when is_integer(s),
    do: wrap(Utc.from_epoch(%{e | scale: :utc, seconds: s - @shift}, table))

  def from_epoch(_, _), do: {:error, :invalid_epoch}

  def to_epoch(%__MODULE__{utc: u}, table \\ nil) do
    with {:ok, e} <- Utc.to_epoch(u, table),
         do: {:ok, %{e | scale: :glonass, seconds: e.seconds + @shift}}
  end

  def diff(%__MODULE__{utc: a}, %__MODULE__{utc: b}, table \\ nil), do: Utc.diff(a, b, table)

  def add(%__MODULE__{utc: u}, seconds, fs \\ 0, table \\ nil),
    do: wrap(Utc.add(u, seconds, fs, table))

  defp wrap({:ok, u}), do: {:ok, %__MODULE__{utc: u}}
  defp wrap(error), do: error
end
