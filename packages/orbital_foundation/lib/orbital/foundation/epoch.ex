defmodule Orbital.Foundation.Epoch do
  @moduledoc """
  Seconds since 2000-01-01T12:00:00 read in the declared time scale.

  In calendar UTC every date counts 86,400 seconds. An inserted leap second
  cannot be expressed in this representation. A floating-point epoch has about
  120 ns resolution in 2026; it is unsuitable for sub-nanosecond clock offsets.
  """

  alias Orbital.Foundation.LeapSeconds.Handle
  alias Orbital.Foundation.TimeScale, as: Scale
  @scales [:tdb, :tai, :utc, :tt, :gps, :ut1, :tcg, :tcb]
  @enforce_keys [:scale, :seconds_since_j2000]
  defstruct [:scale, :seconds_since_j2000]

  @type scale :: :tdb | :tai | :utc | :tt | :gps | :ut1 | :tcg | :tcb
  @type t :: %__MODULE__{scale: scale(), seconds_since_j2000: number()}

  def scales, do: @scales
  defguard is_scale(value) when value in @scales

  @doc "Parses a lowercase scale label without creating atoms."
  for scale <- @scales do
    def parse_scale(unquote(Atom.to_string(scale))), do: {:ok, unquote(scale)}
  end

  def parse_scale(_), do: {:error, :invalid_time_scale}

  @doc "Creates an epoch."
  def new!(seconds_since_j2000, scale \\ :tdb)

  def new!(seconds_since_j2000, scale) when is_scale(scale) and is_number(seconds_since_j2000) do
    %__MODULE__{scale: scale, seconds_since_j2000: seconds_since_j2000}
  end

  def new!(_, _),
    do: raise(ArgumentError, "epoch requires numeric seconds_since_j2000 and a known time scale")

  @doc """
  Adds coordinate seconds in the epoch's own scale. For elapsed SI seconds
  across a UTC leap or between UT1 readings, convert each endpoint to TAI.
  """
  def add(%__MODULE__{} = epoch, delta_seconds) when is_number(delta_seconds) do
    %{epoch | seconds_since_j2000: epoch.seconds_since_j2000 + delta_seconds}
  end

  @doc "Coordinate seconds from b to a in their common scale."
  def diff(%__MODULE__{scale: scale} = a, %__MODULE__{scale: scale} = b),
    do: a.seconds_since_j2000 - b.seconds_since_j2000

  @doc "Orders coordinates in the same scale."
  def compare(%__MODULE__{scale: scale} = a, %__MODULE__{scale: scale} = b) do
    cond do
      a.seconds_since_j2000 < b.seconds_since_j2000 -> :lt
      a.seconds_since_j2000 > b.seconds_since_j2000 -> :gt
      true -> :eq
    end
  end

  @doc "Numeric J2000 coordinate for models that accept floating-point absolute time."
  def to_seconds(%__MODULE__{seconds_since_j2000: seconds}), do: seconds

  @doc """
  Converts an epoch to the target scale. When converting to or from UT1, pass
  `ut1_utc: seconds` for this instant and side of the leap. A single DUT1
  cannot distinguish the inserted UTC second from the midnight alias.
  Pass `leap_seconds: handle` from `LeapSeconds.pin/3` to select a publication.
  Identity conversions preserve the epoch without consulting external offsets.
  """
  def convert(epoch, target, opts \\ [])

  def convert(%__MODULE__{scale: src, seconds_since_j2000: s} = epoch, target, opts)
      when is_scale(src) and is_scale(target) and is_number(s) do
    with {:ok, dut1} <- offset(opts, src, target),
         seconds when is_number(seconds) <- route(s, src, target, dut1) do
      {:ok, %{epoch | scale: target, seconds_since_j2000: seconds}}
    end
  rescue
    ArithmeticError -> {:error, :epoch_out_of_range}
  end

  def convert(_, _, _), do: {:error, :invalid_epoch_or_scale}

  def convert!(epoch, target, opts \\ []) do
    case convert(epoch, target, opts) do
      {:ok, result} -> result
      {:error, reason} -> raise ArgumentError, "epoch conversion failed: #{inspect(reason)}"
    end
  end

  defp offset([], src, target) when src != target and (src == :ut1 or target == :ut1),
    do: {:error, :missing_ut1_utc}

  defp offset([], _, _), do: {:ok, nil}
  defp offset([ut1_utc: dut1], _, _) when is_number(dut1), do: {:ok, dut1}

  defp offset([leap_seconds: %Handle{} = h], src, dst) do
    with {:ok, nil} <- offset([], src, dst), do: {:ok, {nil, h}}
  end

  defp offset([leap_seconds: %Handle{} = h, ut1_utc: d], _, _) when is_number(d),
    do: {:ok, {d, h}}

  defp offset([ut1_utc: d, leap_seconds: %Handle{} = h], _, _) when is_number(d),
    do: {:ok, {d, h}}

  defp offset(_, _, _), do: {:error, :invalid_conversion_options}

  # Walk the unique path in UT1–UTC–TAI–TT–TDB–TCB, with GPS off TAI and TCG off TT.
  defp route({:error, _} = error, _, _, _), do: error
  defp route(s, same, same, _), do: s
  defp route(s, :ut1, dst, {d, _} = opts), do: route(Scale.ut1_to_utc(s, d), :utc, dst, opts)
  defp route(s, :ut1, dst, d), do: route(Scale.ut1_to_utc(s, d), :utc, dst, d)
  defp route(s, :utc, :ut1, {d, _}), do: Scale.utc_to_ut1(s, d)
  defp route(s, :utc, :ut1, d), do: Scale.utc_to_ut1(s, d)
  defp route(s, :utc, dst, {_, h} = opts), do: route(Scale.utc_to_tai(s, h), :tai, dst, opts)
  defp route(s, :utc, dst, d), do: route(Scale.utc_to_tai(s), :tai, dst, d)
  defp route(s, :gps, dst, d), do: route(Scale.gps_to_tai(s), :tai, dst, d)
  defp route(s, :tai, :gps, _), do: Scale.tai_to_gps(s)

  defp route(s, :tai, dst, {_, h} = opts) when dst in [:utc, :ut1],
    do: route(Scale.tai_to_utc(s, h), :utc, dst, opts)

  defp route(s, :tai, dst, d) when dst in [:utc, :ut1],
    do: route(Scale.tai_to_utc(s), :utc, dst, d)

  defp route(s, :tai, dst, d), do: route(Scale.tai_to_tt(s), :tt, dst, d)
  defp route(s, :tcg, dst, d), do: route(Scale.tcg_to_tt(s), :tt, dst, d)
  defp route(s, :tt, :tcg, _), do: Scale.tt_to_tcg(s)
  defp route(s, :tt, dst, d) when dst in [:tcb, :tdb], do: route(Scale.tt_to_tdb(s), :tdb, dst, d)
  defp route(s, :tt, dst, d), do: route(Scale.tt_to_tai(s), :tai, dst, d)
  defp route(s, :tcb, dst, d), do: route(Scale.tcb_to_tdb(s), :tdb, dst, d)
  defp route(s, :tdb, :tcb, _), do: Scale.tdb_to_tcb(s)
  defp route(s, :tdb, dst, d), do: route(Scale.tdb_to_tt(s), :tt, dst, d)

  @gps_start Date.diff(~D[1980-01-06], ~D[2000-01-01]) * 86_400 - 43_200
  @week 604_800
  @doc "Builds a GPS epoch from a full week number and seconds of week."
  def from_gps_week(week, sow)
      when is_integer(week) and week >= 0 and is_number(sow) and sow >= 0 and sow < @week,
      do: {:ok, new!(@gps_start + week * @week + sow, :gps)}

  def from_gps_week(_, _), do: {:error, :invalid_gps_week}

  @doc "Returns the full GPS week and seconds of week. GPS week tags begin on 1980-01-06."
  def gps_week(%__MODULE__{scale: :gps, seconds_since_j2000: s})
      when is_number(s) and s >= @gps_start do
    week = div(floor(s) - @gps_start, @week)
    {:ok, {week, s - (@gps_start + week * @week)}}
  end

  def gps_week(_), do: {:error, :invalid_gps_epoch}
end
