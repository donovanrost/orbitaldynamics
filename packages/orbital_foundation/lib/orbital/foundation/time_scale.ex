defmodule Orbital.Foundation.TimeScale do
  @moduledoc """
  Defining time-scale conversions on seconds from noon J2000 in the source scale.
  Functions return numeric seconds, or a tagged error for UTC table limits.
  DUT1 is UT1 − UTC in seconds at the instant, supplied by the caller.

  TT/TCG and TDB/TCB use the IAU defining linear relations (IERS Conventions
  2010, chapter 10). TT/TDB uses the geocentric seven-term approximation in
  USNO Circular 179, equation 2.6 (maximum error about 10 microseconds over 1600–2200).
  Daily comparisons with geocentric ERFA dtdb over 1972–2100 gave a maximum
  difference of 9.29 microseconds.
  """

  alias Orbital.Foundation.LeapSeconds

  # J2000 minus 1977-01-01 00:00:32.184, in seconds.
  @origin_interval Date.diff(~D[2000-01-01], ~D[1977-01-01]) * 86_400 + 43_200 - 32.184
  @lg 6.969290134e-10
  @lb 1.550519768e-8
  @tdb0 -6.55e-5

  def tai_to_tt(s), do: s + 32.184
  def tt_to_tai(s), do: s - 32.184
  def tai_to_gps(s), do: s - 19
  def gps_to_tai(s), do: s + 19
  def utc_to_ut1(s, dut1), do: s + dut1
  def ut1_to_utc(s, dut1), do: s - dut1
  defdelegate tai_to_utc(s), to: LeapSeconds, as: :utc_from_tai

  defdelegate tai_to_utc(s, handle), to: LeapSeconds, as: :utc_from_tai

  def utc_to_tai(s, handle) do
    with offset when is_integer(offset) <- LeapSeconds.tai_minus_utc(s, handle), do: s + offset
  end

  def utc_to_tai(s) do
    with offset when is_integer(offset) <- LeapSeconds.tai_minus_utc(s), do: s + offset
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
  @doc false
  def tdb_minus_tt(s), do: geocentric_tdb_minus_tt(s)
  # One inverse iteration suffices: the model's amplitude times its slope is below 1 ps.
  def tdb_to_tt(s), do: s + tt_minus_tdb(s)
  @doc false
  def tt_minus_tdb(s), do: -geocentric_tdb_minus_tt(s)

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
