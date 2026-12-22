defmodule Orbital.Foundation.Epoch do
  @moduledoc """
  Seconds since 2000-01-01T12:00:00 read in the declared time scale.

  In calendar UTC every date counts 86,400 seconds. An inserted leap second
  cannot be expressed in this representation. The coordinate is split into floor
  seconds and a nonnegative integer fraction in femtoseconds. Use compare/2
  for chronological order and diff/2 before projecting to model seconds.
  """

  alias Orbital.Foundation.LeapSeconds
  alias Orbital.Foundation.LeapSeconds.Handle
  alias Orbital.Foundation.TimeScale, as: Scale
  @scales [:tdb, :tai, :utc, :tt, :gps, :ut1, :tcg, :tcb]
  @unit 1_000_000_000_000_000
  @enforce_keys [:scale, :seconds, :femtoseconds]
  defstruct @enforce_keys
  @type scale :: :tdb | :tai | :utc | :tt | :gps | :ut1 | :tcg | :tcb
  @type t :: %__MODULE__{scale: scale(), seconds: integer(), femtoseconds: 0..999_999_999_999_999}

  def scales, do: @scales
  defguard is_scale(value) when value in @scales

  defguard is_epoch(e)
           when is_struct(e, __MODULE__) and is_scale(e.scale) and is_integer(e.seconds) and
                  is_integer(e.femtoseconds) and e.femtoseconds >= 0 and e.femtoseconds < @unit

  def valid?(e) when is_epoch(e), do: true
  def valid?(_), do: false

  @doc "Parses a lowercase scale label without creating atoms."
  for scale <- @scales do
    def parse_scale(unquote(Atom.to_string(scale))), do: {:ok, unquote(scale)}
  end

  def parse_scale(_), do: {:error, :invalid_time_scale}

  @doc """
  Builds an epoch from a number of seconds. Float inputs already have limited
  precision. Splitting and rounding the fractional part adds at most 1 fs.
  Use new!/3 for exact decimal input.
  """
  def new!(s, scale \\ :tdb)
  def new!(s, scale) when is_scale(scale) and is_integer(s), do: build(s, 0, scale)

  def new!(s, scale) when is_scale(scale) and is_float(s) do
    w = trunc(s)
    normalize(w, round((s - w) * @unit), scale)
  end

  def new!(_, _),
    do: raise(ArgumentError, "epoch requires numeric seconds and a known time scale")

  @doc "Builds an exact coordinate, carrying or borrowing whole seconds as necessary."
  def new!(s, fs, scale) when is_integer(s) and is_integer(fs) and is_scale(scale),
    do: normalize(s, fs, scale)

  def new!(_, _, _), do: raise(ArgumentError, "invalid epoch parts or scale")

  defp build(s, fs, scale), do: %__MODULE__{scale: scale, seconds: s, femtoseconds: fs}
  defp normalize(s, fs, scale) when fs >= 0 and fs < @unit, do: build(s, fs, scale)
  defp normalize(s, fs, scale) when fs < 0 and fs >= -@unit, do: build(s - 1, fs + @unit, scale)

  defp normalize(s, fs, scale) when fs >= @unit and fs < 2 * @unit,
    do: build(s + 1, fs - @unit, scale)

  defp normalize(s, fs, scale),
    do: build(s + Integer.floor_div(fs, @unit), Integer.mod(fs, @unit), scale)

  @doc """
  Adds coordinate seconds in the epoch's own scale, rounding float deltas
  as in new!/2. For elapsed SI seconds across a UTC leap or between UT1
  readings, convert each endpoint to TAI.
  """
  def add(%__MODULE__{} = e, dt) when is_integer(dt), do: %{e | seconds: e.seconds + dt}

  def add(%__MODULE__{} = e, dt) when is_float(dt) do
    w = trunc(dt)
    normalize(e.seconds + w, e.femtoseconds + round((dt - w) * @unit), e.scale)
  end

  @doc "Adds an exact, signed number of seconds and femtoseconds."
  def add(%__MODULE__{} = e, s, fs) when is_integer(s) and is_integer(fs),
    do: normalize(e.seconds + s, e.femtoseconds + fs, e.scale)

  @doc "Exact a minus b as floor seconds and a nonnegative femtosecond fraction."
  def diff_exact(%__MODULE__{scale: scale} = a, %__MODULE__{scale: scale} = b) do
    s = a.seconds - b.seconds
    fs = a.femtoseconds - b.femtoseconds
    if fs < 0, do: {s - 1, fs + @unit}, else: {s, fs}
  end

  @doc "Coordinate seconds from b to a. Only the interval is converted to a float."
  def diff(%__MODULE__{scale: scale} = a, %__MODULE__{scale: scale} = b),
    do: project(a.seconds - b.seconds, a.femtoseconds - b.femtoseconds)

  # Keep the terms of the same sign to avoid cancellation at a second boundary.
  defp project(s, 0), do: s * 1.0
  defp project(s, fs) when s < 0 and fs > 0, do: s + 1 + (fs - @unit) / @unit
  defp project(s, fs) when s > 0 and fs < 0, do: s - 1 + (fs + @unit) / @unit
  defp project(s, fs), do: s + fs / @unit

  @doc "Orders coordinates in the same scale. Use as the comparator in Enum.sort/2."
  def compare(%__MODULE__{scale: scale} = a, %__MODULE__{scale: scale} = b) do
    cond do
      a.seconds < b.seconds -> :lt
      a.seconds > b.seconds -> :gt
      a.femtoseconds < b.femtoseconds -> :lt
      a.femtoseconds > b.femtoseconds -> :gt
      true -> :eq
    end
  end

  @doc "Lossy absolute coordinate for models that tolerate floating-point J2000 seconds."
  def to_seconds(%__MODULE__{seconds: s, femtoseconds: fs}), do: project(s, fs)

  @doc "Exact JSON-compatible representation of an instant."
  def to_map(%__MODULE__{} = e),
    do: %{
      "scale" => Atom.to_string(e.scale),
      "seconds" => e.seconds,
      "femtoseconds" => e.femtoseconds
    }

  @doc "Reads a canonical epoch. Rejects non-normalized fractions."
  def from_map(%{"scale" => label, "seconds" => s, "femtoseconds" => fs})
      when is_integer(s) and is_integer(fs) and fs >= 0 and fs < @unit do
    with {:ok, scale} <- parse_scale(label), do: {:ok, build(s, fs, scale)}
  end

  def from_map(_), do: {:error, :invalid_epoch}

  @doc """
  Converts an epoch to the target scale. When converting to or from UT1, pass
  `ut1_utc: seconds` for this instant and side of the leap. A single DUT1
  cannot distinguish the inserted UTC second from the midnight alias.
  Pass `leap_seconds: handle` from `LeapSeconds.pin/3` to select a publication.
  Identity conversions preserve the epoch without consulting external offsets.
  """
  def convert(epoch, target, opts \\ [])

  # Single-hop conversions need only one allocation for the new scale and seconds.
  def convert(%__MODULE__{scale: :utc} = e, :tai, []) when is_epoch(e) do
    with offset when is_integer(offset) <- LeapSeconds.tai_minus_utc(e.seconds),
         do: {:ok, build(e.seconds + offset, e.femtoseconds, :tai)}
  end

  def convert(%__MODULE__{scale: :tai} = e, :utc, []) when is_epoch(e) do
    with utc when is_integer(utc) <- LeapSeconds.utc_from_tai(e.seconds),
         do: {:ok, build(utc, e.femtoseconds, :utc)}
  end

  def convert(%__MODULE__{scale: src} = epoch, target, opts)
      when is_epoch(epoch) and is_scale(target) do
    with {:ok, dut1} <- offset(opts, src, target),
         %__MODULE__{} = result <- route(epoch, src, target, dut1) do
      {:ok, %{result | scale: target}}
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
  defp route(s, :ut1, dst, {d, _} = opts), do: route(add(s, -d), :utc, dst, opts)
  defp route(s, :ut1, dst, d), do: route(add(s, -d), :utc, dst, d)
  defp route(s, :utc, :ut1, {d, _}), do: add(s, d)
  defp route(s, :utc, :ut1, d), do: add(s, d)
  defp route(s, :utc, dst, {_, h} = opts), do: route(utc_to_tai(s, h), :tai, dst, opts)
  defp route(s, :utc, dst, d), do: route(utc_to_tai(s, nil), :tai, dst, d)
  defp route(s, :gps, dst, d), do: route(add(s, 19), :tai, dst, d)
  defp route(s, :tai, :gps, _), do: add(s, -19)

  defp route(s, :tai, dst, {_, h} = opts) when dst in [:utc, :ut1],
    do: route(tai_to_utc(s, h), :utc, dst, opts)

  defp route(s, :tai, dst, d) when dst in [:utc, :ut1],
    do: route(tai_to_utc(s, nil), :utc, dst, d)

  defp route(s, :tai, dst, d), do: route(add(s, 32, 184_000_000_000_000), :tt, dst, d)
  defp route(s, :tcg, dst, d), do: route(add(s, Scale.tt_minus_tcg(to_seconds(s))), :tt, dst, d)
  defp route(s, :tt, :tcg, _), do: add(s, Scale.tcg_minus_tt(to_seconds(s)))

  defp route(s, :tt, dst, d) when dst in [:tcb, :tdb],
    do: route(add(s, Scale.tdb_minus_tt(to_seconds(s))), :tdb, dst, d)

  defp route(s, :tt, dst, d), do: route(add(s, -32, -184_000_000_000_000), :tai, dst, d)
  defp route(s, :tcb, dst, d), do: route(add(s, Scale.tdb_minus_tcb(to_seconds(s))), :tdb, dst, d)
  defp route(s, :tdb, :tcb, _), do: add(s, Scale.tcb_minus_tdb(to_seconds(s)))
  defp route(s, :tdb, dst, d), do: route(add(s, Scale.tt_minus_tdb(to_seconds(s))), :tt, dst, d)

  defp utc_to_tai(e, handle) do
    with n when is_integer(n) <- LeapSeconds.tai_minus_utc(e.seconds, handle), do: add(e, n)
  end

  defp tai_to_utc(e, handle) do
    value =
      if handle,
        do: LeapSeconds.utc_from_tai(e.seconds, handle),
        else: LeapSeconds.utc_from_tai(e.seconds)

    with s when is_integer(s) <- value, do: %{e | seconds: s}
  end

  @gps_start Date.diff(~D[1980-01-06], ~D[2000-01-01]) * 86_400 - 43_200
  @week 604_800
  @doc "Builds a GPS epoch from a full week number and seconds of week."
  def from_gps_week(week, sow)
      when is_integer(week) and week >= 0 and is_number(sow) and sow >= 0 and sow < @week,
      do: {:ok, add(new!(@gps_start + week * @week, :gps), sow)}

  def from_gps_week(_, _), do: {:error, :invalid_gps_week}

  def from_gps_week(week, sow, fs)
      when is_integer(week) and week >= 0 and is_integer(sow) and sow >= 0 and sow < @week and
             is_integer(fs) and fs >= 0 and fs < @unit,
      do: {:ok, new!(@gps_start + week * @week + sow, fs, :gps)}

  def from_gps_week(_, _, _), do: {:error, :invalid_gps_week}

  @doc "Full GPS week, whole seconds of week and femtoseconds, starting 1980-01-06."
  def gps_week(%__MODULE__{scale: :gps, seconds: s, femtoseconds: fs}) when s >= @gps_start do
    delta = s - @gps_start
    {:ok, {div(delta, @week), rem(delta, @week), fs}}
  end

  def gps_week(_), do: {:error, :invalid_gps_epoch}
end
