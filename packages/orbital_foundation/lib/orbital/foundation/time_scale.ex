defmodule Orbital.Foundation.TimeScale do
  @moduledoc """
  Defining time-scale conversions on seconds from noon J2000 in the source scale.
  Functions return numeric seconds or a tagged error at UTC table limits
  or outside a prepared time model’s coverage.
  DUT1 is UT1 − UTC in seconds at the instant, supplied by the caller.

  TT/TCG and TDB/TCB use the IAU defining linear relations (IERS Conventions
  2010, chapter 10). TT/TDB defaults to the geocentric seven-term approximation in
  USNO Circular 179, equation 2.6 (maximum error about 10 microseconds over 1600–2200).
  Daily comparisons with geocentric ERFA dtdb over 1900–2100 gave a maximum
  difference of 9.284 microseconds. Select the full Fairhead–Bretagnon series
  explicitly for closer agreement or a terrestrial observer correction.
  Select a prepared time ephemeris for a numerical geocentric TT−TDB model.
  """

  alias Orbital.Foundation.{Ellipsoid, FairheadBretagnon, LeapSeconds, SurfaceSite}

  # J2000 minus 1977-01-01 00:00:32.184, in seconds.
  @origin_interval Date.diff(~D[2000-01-01], ~D[1977-01-01]) * 86_400 + 43_200 - 32.184
  @lg 6.969290134e-10
  @lb 1.550519768e-8
  @tdb0 -6.55e-5

  def tai_to_tt(s), do: s + 32.184
  def tt_to_tai(s), do: s - 32.184
  @gnss [gps: 19, galileo: 19, beidou: 33]
  @doc "Nominal integer TAI minus system time in seconds."
  def gnss_offsets, do: @gnss
  def glonass_shift, do: 10_800

  for {system, offset} <- @gnss do
    def unquote(:"tai_to_#{system}")(s), do: s - unquote(offset)
    def unquote(:"#{system}_to_tai")(s), do: s + unquote(offset)
  end

  @doc "TAI minus a fixed-offset scale in milliseconds, or nil for other scales."
  def tai_offset_ms(:tai), do: 0
  def tai_offset_ms(:tt), do: -32_184

  for {system, offset} <- @gnss do
    def tai_offset_ms(unquote(system)), do: unquote(offset * 1000)
  end

  def tai_offset_ms(_), do: nil

  def utc_to_ut1(s, dut1), do: s + dut1
  def ut1_to_utc(s, dut1), do: s - dut1
  defdelegate tai_to_utc(s), to: LeapSeconds, as: :utc_from_tai

  defdelegate tai_to_utc(s, handle), to: LeapSeconds, as: :utc_from_tai

  def utc_to_tai(s, handle) do
    with offset when is_number(offset) <- LeapSeconds.tai_minus_utc(s, handle), do: s + offset
  end

  def utc_to_tai(s) do
    with offset when is_number(offset) <- LeapSeconds.tai_minus_utc(s), do: s + offset
  end

  def tt_to_tcg(s), do: s + tcg_minus_tt(s)
  @doc false
  def tcg_minus_tt(s), do: (@origin_interval + s) * (@lg / (1 - @lg))
  def tcg_to_tt(s), do: s + tt_minus_tcg(s)
  @doc false
  def tt_minus_tcg(s), do: -(@origin_interval + s) * @lg
  def tcb_to_tdb(s), do: s + tdb_minus_tcb(s)
  @doc false
  def tdb_minus_tcb(s), do: @tdb0 - (@origin_interval + s) * @lb
  def tdb_to_tcb(s), do: s + tcb_minus_tdb(s)
  @doc false
  def tcb_minus_tdb(s), do: ((@origin_interval + s) * @lb - @tdb0) / (1 - @lb)

  def tt_to_tdb(s), do: s + tdb_minus_tt(s)
  @doc "Geocentric TDB minus TT in seconds using Circular 179."
  def tdb_minus_tt(s), do: geocentric_tdb_minus_tt(s)
  # One inverse iteration suffices: the model's amplitude times its slope is below 1 ps.
  def tdb_to_tt(s), do: s + tt_minus_tdb(s)
  @doc false
  def tt_minus_tdb(s), do: -geocentric_tdb_minus_tt(s)

  @type observer :: {number(), number(), number()}
  @type tdb_model ::
          :circular_179
          | :fairhead_bretagnon
          | {:fairhead_bretagnon, observer(), number()}
          | struct()

  @doc """
  Returns {east longitude in radians, distance from spin axis in km, signed
  height north of the equatorial plane in km} for an Earth site.
  """
  def tdb_observer(%SurfaceSite{} = site, shape \\ Ellipsoid.wgs84()) do
    {x, y, z} =
      Ellipsoid.to_cartesian(shape, site.latitude_deg, site.longitude_deg, site.altitude_km)

    {site.longitude_deg * (:math.pi() / 180), :math.sqrt(x * x + y * y), z}
  end

  defguardp valid_site(east, u, v, ut)
            when is_number(east) and is_number(u) and u >= 0 and is_number(v) and is_number(ut) and
                   ut >= 0 and ut < 1

  @doc "Stable evidence identifier for a model, or nil for invalid input."
  def tdb_model_id(:circular_179), do: "usno_circular_179_eq_2_6"
  def tdb_model_id(:fairhead_bretagnon), do: "erfa_dtdb_fairhead_bretagnon_1990"

  def tdb_model_id({:fairhead_bretagnon, {east, u, v}, ut}) when valid_site(east, u, v, ut),
    do: tdb_model_id(:fairhead_bretagnon)

  def tdb_model_id(%module{} = model) do
    if function_exported?(module, :tdb_model_id, 1) and
         function_exported?(module, :offset, 3) and function_exported?(module, :tdb_source, 1),
       do: module.tdb_model_id(model)
  end

  def tdb_model_id(_), do: nil

  @doc """
  TDB minus TT in seconds at TT seconds from J2000. Use the offset directly
  to avoid rounding sub-microsecond corrections away at large epochs.

  Choose `:circular_179` (default), `:fairhead_bretagnon` (geocentric), or
  `{:fairhead_bretagnon, observer, ut1_fraction}` for one instant. Supply
  the observer as in `tdb_observer/2` and the fraction of the UT1 day since
  midnight in [0, 1). Reuse that fraction for the inverse at the same event.

  A prepared `Orbital.Foundation.TDBModel` can also supply the geocentric
  correction. Outside its window both directions return a coverage error.
  """
  @spec tdb_minus_tt(number(), tdb_model()) :: float() | {:error, term()}
  def tdb_minus_tt(s, %module{} = model), do: module.offset(model, :tt, s)
  def tdb_minus_tt(s, :circular_179), do: tdb_minus_tt(s)
  def tdb_minus_tt(s, :fairhead_bretagnon), do: FairheadBretagnon.offset(s)

  def tdb_minus_tt(s, {:fairhead_bretagnon, {east, u, v} = site, ut})
      when valid_site(east, u, v, ut), do: FairheadBretagnon.offset(s, site, ut)

  @doc "TT minus TDB at TDB seconds from J2000, direct for a prepared time ephemeris."
  @spec tt_minus_tdb(number(), tdb_model()) :: float() | {:error, term()}
  def tt_minus_tdb(s, %module{} = model), do: module.offset(model, :tdb, s)
  def tt_minus_tdb(s, model), do: -tdb_minus_tt(s, model)

  defp geocentric_tdb_minus_tt(s) do
    t = s / 3_155_760_000

    0.001657 * :math.sin(628.3076 * t + 6.2401) +
      0.000022 * :math.sin(575.3385 * t + 4.2970) +
      0.000014 * :math.sin(1256.6152 * t + 6.1969) +
      0.000005 * :math.sin(606.9777 * t + 4.0212) +
      0.000005 * :math.sin(52.9691 * t + 0.4444) +
      0.000002 * :math.sin(21.3299 * t + 5.5431) +
      0.000010 * t * :math.sin(628.3076 * t + 4.2490)
  end
end
