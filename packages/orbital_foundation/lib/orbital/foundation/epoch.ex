defmodule Orbital.Foundation.Epoch do
  @moduledoc """
  Seconds since 2000-01-01T12:00:00 read in the declared time scale.

  In calendar UTC and GLONASS every date counts 86,400 seconds. An inserted leap second
  requires `Orbital.Foundation.Utc` or `Orbital.Foundation.Glonass`. The coordinate is split into floor
  seconds and a nonnegative integer fraction in femtoseconds. Use compare/2
  for chronological order and diff/2 before projecting to model seconds.
  """

  alias Orbital.Foundation.LeapSeconds
  alias Orbital.Foundation.LeapSeconds.Handle
  alias Orbital.Foundation.TimeScale, as: Scale
  @scales [:tdb, :tai, :utc, :tt, :gps, :ut1, :tcg, :tcb, :galileo, :beidou, :glonass]
  @unit 1_000_000_000_000_000
  @enforce_keys [:scale, :seconds, :femtoseconds]
  defstruct @enforce_keys

  @type scale ::
          :tdb | :tai | :utc | :tt | :gps | :ut1 | :tcg | :tcb | :galileo | :beidou | :glonass
  @type t :: %__MODULE__{scale: scale(), seconds: integer(), femtoseconds: 0..999_999_999_999_999}

  def scales, do: @scales
  defguard is_scale(value) when value in @scales

  defguardp valid_parts(e)
            when is_integer(e.seconds) and
                   is_integer(e.femtoseconds) and e.femtoseconds >= 0 and e.femtoseconds < @unit

  defguard is_epoch(e) when is_struct(e, __MODULE__) and is_scale(e.scale) and valid_parts(e)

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
  For continuous UT1, pass `ut1_tai: seconds` instead.
  Pass `leap_seconds: handle` from `LeapSeconds.pin/3` to select a publication.
  Pass `tdb_model: :fairhead_bretagnon` for the full series or supply a prepared
  `Orbital.Foundation.TDBModel` as `tdb_model` for bounded conversions on routes
  crossing TT/TDB. See `Orbital.Foundation.TimeScale.tdb_minus_tt/2` for
  observer inputs and the default `:circular_179` model.
  Identity conversions preserve the epoch without consulting external offsets.
  """
  def convert(epoch, target, opts \\ [])

  @tt_fs 184_000_000_000_000
  @modern LeapSeconds.modern_start()
  # Specialize the current published interval at compile time. Older epochs
  # use the same signed transition lookup as pinned publications.
  @current elem(LeapSeconds.provenance().last_entry, 0)
  @dat elem(LeapSeconds.provenance().last_entry, 1)
  @shift Scale.glonass_shift()
  for {scale, shift} <- [utc: 0, glonass: @shift] do
    def convert(%__MODULE__{scale: unquote(scale)} = e, :tai, [])
        when valid_parts(e) and e.seconds >= @current + unquote(shift),
        do: {:ok, build(e.seconds + unquote(@dat - shift), e.femtoseconds, :tai)}

    def convert(%__MODULE__{scale: :tai} = e, unquote(scale), [])
        when valid_parts(e) and e.seconds >= @current + @dat,
        do: {:ok, build(e.seconds - unquote(@dat - shift), e.femtoseconds, unquote(scale))}

    def convert(%__MODULE__{scale: unquote(scale)} = e, :tai, [])
        when valid_parts(e) and e.seconds >= @modern + unquote(shift) do
      with offset when is_integer(offset) <- LeapSeconds.tai_minus_utc(e.seconds - unquote(shift)),
           do: {:ok, build(e.seconds - unquote(shift) + offset, e.femtoseconds, :tai)}
    end

    def convert(%__MODULE__{scale: :tai} = e, unquote(scale), [])
        when valid_parts(e) and e.seconds >= @modern + 10 do
      with utc when is_integer(utc) <- LeapSeconds.utc_from_tai(e.seconds),
           do: {:ok, build(utc + unquote(shift), e.femtoseconds, unquote(scale))}
    end

    def convert(%__MODULE__{scale: unquote(scale)} = e, :tai, leap_seconds: %Handle{} = h)
        when valid_parts(e) and e.seconds >= @modern + unquote(shift) do
      with offset when is_integer(offset) <-
             LeapSeconds.tai_minus_utc(e.seconds - unquote(shift), h),
           do: {:ok, build(e.seconds - unquote(shift) + offset, e.femtoseconds, :tai)}
    end

    def convert(%__MODULE__{scale: :tai} = e, unquote(scale), leap_seconds: %Handle{} = h)
        when valid_parts(e) and e.seconds >= @modern + 10 do
      with utc when is_integer(utc) <- LeapSeconds.utc_from_tai(e.seconds, h),
           do: {:ok, build(utc + unquote(shift), e.femtoseconds, unquote(scale))}
    end
  end

  def convert(%__MODULE__{scale: :tai} = e, :tt, []) when valid_parts(e),
    do: {:ok, normalize(e.seconds + 32, e.femtoseconds + @tt_fs, :tt)}

  def convert(%__MODULE__{scale: :tt} = e, :tai, []) when valid_parts(e),
    do: {:ok, normalize(e.seconds - 32, e.femtoseconds - @tt_fs, :tai)}

  for {scale, offset} <- Scale.gnss_offsets() do
    def convert(%__MODULE__{scale: unquote(scale)} = e, :tai, []) when valid_parts(e),
      do: {:ok, build(e.seconds + unquote(offset), e.femtoseconds, :tai)}

    def convert(%__MODULE__{scale: :tai} = e, unquote(scale), []) when valid_parts(e),
      do: {:ok, build(e.seconds - unquote(offset), e.femtoseconds, unquote(scale))}
  end

  def convert(%__MODULE__{scale: :utc} = e, :glonass, [])
      when valid_parts(e) and e.seconds >= @current,
      do: {:ok, build(e.seconds + @shift, e.femtoseconds, :glonass)}

  def convert(%__MODULE__{scale: :glonass} = e, :utc, [])
      when valid_parts(e) and e.seconds >= @current + @shift,
      do: {:ok, build(e.seconds - @shift, e.femtoseconds, :utc)}

  def convert(%__MODULE__{scale: src} = epoch, target, opts)
      when is_epoch(epoch) and is_scale(target) do
    with {:ok, dut1} <- offset(opts, src, target),
         %__MODULE__{} = result <- route(epoch, src, target, dut1) do
      {:ok, %{result | scale: target}}
    else
      {:barycentric, model, d} ->
        with %__MODULE__{} = result <- barycentric(epoch, src, target, d, model),
             do: {:ok, %{result | scale: target}}

      error ->
        error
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

  defp offset([ut1_tai: d], _, _), do: continuous(d, nil)
  defp offset([ut1_tai: d, leap_seconds: %Handle{} = h], _, _), do: continuous(d, h)
  defp offset([leap_seconds: %Handle{} = h, ut1_tai: d], _, _), do: continuous(d, h)

  defp offset(opts, src, dst) when is_list(opts) do
    with true <- Keyword.keyword?(opts),
         {{:tdb_model, model}, rest} <- List.keytake(opts, :tdb_model, 0),
         false <- Keyword.has_key?(rest, :tdb_model),
         id when is_binary(id) <- Scale.tdb_model_id(model),
         {:ok, d} <- offset(rest, src, dst) do
      if model != :circular_179 and src in [:tdb, :tcb] != dst in [:tdb, :tcb],
        do: {:barycentric, model, d},
        else: {:ok, d}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_conversion_options}
    end
  end

  defp offset(_, _, _), do: {:error, :invalid_conversion_options}

  defp continuous(d, h) when is_number(d), do: {:ok, {{:tai, 0, d}, h}}
  # Keep the integer and small correction separate to preserve fs at EOP nodes.
  defp continuous({n, d}, h) when is_integer(n) and is_number(d), do: {:ok, {{:tai, n, d}, h}}
  defp continuous(_, _), do: {:error, :invalid_conversion_options}

  # Only the TT/TDB edge depends on the model. Route either side normally.
  defp barycentric(e, src, dst, d, %module{} = model) do
    {from, to} = if src in [:tdb, :tcb], do: {:tdb, :tt}, else: {:tt, :tdb}

    with %__MODULE__{} = input <- route(e, src, from, d),
         dt when is_float(dt) <- module.offset(model, from, %{input | scale: from}) do
      route(add(input, dt), to, dst, d)
    end
  end

  defp barycentric(e, src, dst, d, model) when src in [:tdb, :tcb] do
    tdb = route(e, src, :tdb, d)
    route(add(tdb, Scale.tt_minus_tdb(to_seconds(tdb), model)), :tt, dst, d)
  end

  defp barycentric(e, src, dst, d, model) do
    with %__MODULE__{} = tt <- route(e, src, :tt, d) do
      route(add(tt, Scale.tdb_minus_tt(to_seconds(tt), model)), :tdb, dst, d)
    end
  end

  # UT1 attaches to either UTC or TAI according to the supplied offset.
  defp route({:error, _} = error, _, _, _), do: error
  defp route(s, same, same, _), do: s

  defp route(s, :glonass, :utc, opts), do: checked_utc(add(s, -@shift), handle(opts))

  defp route(s, :utc, :glonass, opts) do
    with %__MODULE__{} <- checked_utc(s, handle(opts)), do: add(s, @shift)
  end

  defp route(s, :glonass, dst, opts), do: route(add(s, -@shift), :utc, dst, opts)

  defp route(s, src, :glonass, opts) do
    with %__MODULE__{} = utc <- route(s, src, :utc, opts), do: add(utc, @shift)
  end

  defp route(s, :ut1, dst, {{:tai, n, d}, _} = opts),
    do: route(add(add(s, -d), -n), :tai, dst, opts)

  defp route(s, :tai, :ut1, {{:tai, n, d}, _}), do: add(add(s, n), d)

  # On modern series samples DAT cancels the integer part of UT1−TAI.
  # Validate the label even when the net integer correction is zero.
  defp route(s, :utc, :ut1, {{:tai, n, d}, h}) when s.seconds >= @modern do
    with dat when is_integer(dat) <- LeapSeconds.tai_minus_utc(s.seconds, h) do
      if dat == -n, do: add(s, d), else: add(add(s, dat + n), d)
    end
  end

  defp route(s, :utc, :ut1, {{:tai, _, _}, h} = opts),
    do: route(utc_to_tai(s, h), :tai, :ut1, opts)

  defp route(s, :ut1, :utc, {d, h}), do: checked_utc(add(s, -d), h)
  defp route(s, :ut1, :utc, d), do: checked_utc(add(s, -d), nil)
  defp route(s, :ut1, dst, {d, _} = opts), do: route(add(s, -d), :utc, dst, opts)
  defp route(s, :ut1, dst, d), do: route(add(s, -d), :utc, dst, d)
  defp route(s, :utc, :ut1, {d, h}), do: fixed_ut1(s, d, h)
  defp route(s, :utc, :ut1, d), do: fixed_ut1(s, d, nil)
  defp route(s, :utc, dst, {_, h} = opts), do: route(utc_to_tai(s, h), :tai, dst, opts)
  defp route(s, :utc, dst, d), do: route(utc_to_tai(s, nil), :tai, dst, d)

  for {scale, offset} <- Scale.gnss_offsets() do
    defp route(s, unquote(scale), dst, d), do: route(add(s, unquote(offset)), :tai, dst, d)
    defp route(s, :tai, unquote(scale), _), do: add(s, -unquote(offset))
  end

  defp route(s, :tai, dst, {_, h} = opts) when dst in [:utc, :ut1],
    do: route(tai_to_utc(s, h), :utc, dst, opts)

  defp route(s, :tai, dst, d) when dst in [:utc, :ut1],
    do: route(tai_to_utc(s, nil), :utc, dst, d)

  defp route(s, :tai, dst, d), do: route(add(s, 32, @tt_fs), :tt, dst, d)
  defp route(s, :tcg, dst, d), do: route(add(s, Scale.tt_minus_tcg(to_seconds(s))), :tt, dst, d)
  defp route(s, :tt, :tcg, _), do: add(s, Scale.tcg_minus_tt(to_seconds(s)))

  defp route(s, :tt, dst, d) when dst in [:tcb, :tdb],
    do: route(add(s, Scale.tdb_minus_tt(to_seconds(s))), :tdb, dst, d)

  defp route(s, :tt, dst, d), do: route(add(s, -32, -@tt_fs), :tai, dst, d)
  defp route(s, :tcb, dst, d), do: route(add(s, Scale.tdb_minus_tcb(to_seconds(s))), :tdb, dst, d)
  defp route(s, :tdb, :tcb, _), do: add(s, Scale.tcb_minus_tdb(to_seconds(s)))
  defp route(s, :tdb, dst, d), do: route(add(s, Scale.tt_minus_tdb(to_seconds(s))), :tt, dst, d)

  defp handle({_, h}), do: h
  defp handle(_), do: nil

  defp fixed_ut1(s, d, h) do
    with %__MODULE__{} <- checked_utc(s, h), do: add(s, d)
  end

  defp checked_utc(e, h) do
    with %__MODULE__{} <- utc_to_tai(e, h), do: e
  end

  defp utc_to_tai(%{seconds: s, femtoseconds: f} = e, _) when s < @modern do
    with {:ok, t, fs} <- Orbital.Foundation.UtcHistory.forward(s, f, false),
         do: build(t, fs, e.scale)
  end

  defp utc_to_tai(e, handle) do
    with n when is_integer(n) <- LeapSeconds.tai_minus_utc(e.seconds, handle), do: add(e, n)
  end

  defp tai_to_utc(%{seconds: s, femtoseconds: f} = e, _) when s < @modern + 10 do
    case Orbital.Foundation.UtcHistory.inverse(s, f) do
      {:ok, u, fs, false} -> build(u, fs, e.scale)
      {:ok, _, _, true} -> {:error, :unrepresentable_utc_leap_second}
      error -> error
    end
  end

  defp tai_to_utc(e, handle) do
    with s when is_integer(s) <- LeapSeconds.utc_from_tai(e.seconds, handle),
         do: %{e | seconds: s}
  end
end
