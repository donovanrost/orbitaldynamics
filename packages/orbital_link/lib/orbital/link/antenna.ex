defmodule Orbital.Link.Antenna do
  @moduledoc """
  Reciprocal far-field power gain for one frequency. Boresight is +Z. Polar
  angle theta runs from +Z to -Z and azimuth phi turns from +X toward +Y.
  Directions in the vector API must be unit vectors in this frame.

  Analytic patterns use a caller-supplied absolute floor to approximate the
  sidelobe and backlobe region. They do not resolve individual sidelobes.
  Use measured total gains in `Antenna.Table` for an asymmetric pattern.

      iex> p = Orbital.Link.Antenna.gaussian(12, 30, -18)
      iex> Orbital.Link.Antenna.gain_dbi(p, 15, 0)
      9.0
  """
  alias Orbital.Link.Antenna.Table
  @rad :math.pi() / 180
  @c 299_792_458.0

  @doc "Constant gain in dBi in every direction."
  def isotropic(peak) when is_number(peak), do: {:isotropic, peak}

  @doc "Forward cosine-to-the-exponent power pattern, with an absolute floor in dBi."
  def cosine(peak, n, floor)
      when is_number(peak) and is_number(n) and n > 0 and is_number(floor) and floor <= peak,
      do: {:cosine, peak, 10 * n, floor}

  @doc "Cosine power with full half-power beamwidth in degrees (3.0103 dB down at half-width)."
  def cosine_hpbw(peak, width, floor) when is_number(width) and width > 0 and width < 180 do
    # log(cos(x)) = -2 atanh(tan(x/2)^2) avoids cancellation for narrow beams.
    cosine(peak, :math.log(0.5) / log_cos(width * @rad / 2), floor)
  end

  @doc "Circular Gaussian with a 12 dB quadratic coefficient (3.000 dB down at half-width)."
  def gaussian(peak, width, floor)
      when is_number(peak) and is_number(width) and width > 0 and width <= 360 and
             is_number(floor) and floor <= peak,
      do: {:gaussian, peak, width, floor}

  @doc "Gain of a circular aperture in dBi, including the supplied aperture efficiency."
  def aperture_gain_dbi(diameter_m, frequency_hz, efficiency)
      when is_number(diameter_m) and diameter_m > 0 and is_number(frequency_hz) and
             frequency_hz > 0 and is_number(efficiency) and efficiency > 0 and efficiency <= 1 do
    10 * :math.log10(efficiency) + 20 * :math.log10(:math.pi() * diameter_m * frequency_hz / @c)
  end

  @doc "Approximate full beamwidth kλ/D in degrees (k about 70 for a tapered feed, 58.4 for uniform illumination)."
  def half_power_beamwidth_deg(diameter_m, frequency_hz, k \\ 70.0)
      when is_number(diameter_m) and diameter_m > 0 and is_number(frequency_hz) and
             frequency_hz > 0 and is_number(k) and k > 0,
      do: k * @c / frequency_hz / diameter_m

  @doc "Maximum sampled or analytic gain in dBi, including peaks away from boresight."
  def peak_gain_dbi(%Table{peak_dbi: peak}), do: peak
  def peak_gain_dbi(pattern), do: elem(pattern, 1)

  @doc "Gain toward an antenna-frame unit direction."
  def gain_dbi({:isotropic, peak}, {_x, _y, _z}), do: peak

  def gain_dbi({:cosine, peak, scale, floor}, {x, y, z}) when z > 0.999999 do
    # The transverse component retains angles too small to distinguish z from one.
    angle = :math.atan2(:math.sqrt(x * x + y * y), z)
    max(floor, peak + scale * log_cos(angle) / :math.log(10))
  end

  def gain_dbi({:cosine, peak, scale, floor}, {_, _, z}), do: cosine_gain(peak, scale, floor, z)

  def gain_dbi(%Table{columns: n} = p, {x, y, z}) when n > 1,
    do: Table.sample(p, polar(x, y, z), :math.atan2(y, x) / @rad)

  def gain_dbi(p, {x, y, z}), do: gain_dbi(p, polar(x, y, z), 0)

  @doc "Gain at polar angle theta (0..180 degrees) and periodic azimuth phi in degrees."
  def gain_dbi(p, theta, phi)
      when is_number(theta) and theta >= 0 and theta <= 180 and is_number(phi) do
    case p do
      {:isotropic, peak} ->
        peak

      {:cosine, _, _, floor} when theta >= 90 ->
        floor

      {:cosine, peak, scale, floor} ->
        max(floor, peak + scale * log_cos(theta * @rad) / :math.log(10))

      {:gaussian, peak, width, floor} ->
        ratio = theta / width
        max(floor, peak - 12 * ratio * ratio)

      %Table{} ->
        Table.sample(p, theta, phi)
    end
  end

  @doc "Positive loss in dB relative to the pattern maximum."
  def pointing_loss_db(pattern, theta, phi \\ 0),
    do: peak_gain_dbi(pattern) - gain_dbi(pattern, theta, phi)

  defp log_cos(angle) when angle < 0.01 do
    t = :math.tan(angle / 2)
    -2 * :math.atanh(t * t)
  end

  defp log_cos(angle), do: :math.log(:math.cos(angle))

  defp polar(x, y, z), do: :math.atan2(:math.sqrt(x * x + y * y), z) / @rad
  defp cosine_gain(_, _, floor, z) when z <= 0, do: floor
  defp cosine_gain(peak, scale, floor, z), do: max(floor, peak + scale * :math.log10(min(z, 1.0)))
end
