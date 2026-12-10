defmodule Orbital.Link.Polarization do
  @moduledoc """
  Pure polarization states use the signed minor/major electric-field ratio,
  positive for IEEE right-hand rotation (clockwise looking along propagation).
  Describe both the wave and the receive antenna's matched wave for the same
  Tx-to-Rx direction. Axial ratio is constant with look angle. Relative tilt
  is the wave major axis minus the receiver major axis about propagation.

      iex> Orbital.Link.Polarization.plf(1, -1, 20)
      0.0
  """
  alias Orbital.Foundation.Vector3
  @rad :math.pi() / 180
  @doc "Build a signed state. Linear is 0. Circular is ±1 at axial ratio 0 dB."
  def state(:linear), do: 0.0
  def state(hand), do: state(hand, 0)

  def state(hand, ar_db) when hand in [:rhcp, :lhcp] and is_number(ar_db) and ar_db >= 0 do
    ratio = :math.pow(10, -ar_db / 20)
    if hand == :rhcp, do: ratio, else: -ratio
  end

  @doc "Power coupling factor from the squared Jones overlap for two pure states."
  def plf(wave, receiver, tilt_deg)
      when is_number(wave) and wave >= -1 and wave <= 1 and is_number(receiver) and receiver >= -1 and
             receiver <= 1 and is_number(tilt_deg) do
    case plf_bounds(wave, receiver) do
      {same, same} -> same
      {best, worst} -> tilted_overlap(best, worst, tilt_deg)
    end
  end

  defp tilted_overlap(best, worst, tilt_deg) do
    # Reduce around the nearest principal axis so tiny deviations from a null survive.
    angle = abs(:math.fmod(tilt_deg, 180.0))
    acute = min(angle, 180 - angle)

    if acute <= 45 do
      a = acute * @rad
      min(1.0, best * :math.pow(:math.cos(a), 2) + worst * :math.pow(:math.sin(a), 2))
    else
      a = (90 - acute) * @rad
      min(1.0, best * :math.pow(:math.sin(a), 2) + worst * :math.pow(:math.cos(a), 2))
    end
  end

  @doc "Best and worst power coupling over uncontrolled relative tilt."
  def plf_bounds(a, b)
      when is_number(a) and a >= -1 and a <= 1 and is_number(b) and b >= -1 and b <= 1 do
    denominator = (1 + a * a) * (1 + b * b)
    {min(1.0, (1 + a * b) * (1 + a * b) / denominator), min(1.0, (a + b) * (a + b) / denominator)}
  end

  @doc "Loss from a power coupling factor. A null gives :infinity unless the caller supplies a finite isolation cap."
  def loss_db(factor, cap \\ :infinity)

  def loss_db(factor, cap)
      when factor == 0 and (cap == :infinity or (is_number(cap) and cap >= 0)), do: cap

  def loss_db(factor, cap)
      when is_number(factor) and factor > 0 and factor <= 1 and
             (cap == :infinity or (is_number(cap) and cap >= 0)),
      do: min(cap, -10 * :math.log10(factor))

  @doc """
  Signed wave-minus-receiver angle about the Tx-to-Rx unit vector, plus
  supplied Faraday rotation in degrees. Pass {state, unit_reference} for each
  antenna in a common frame (see Antenna.Mount.reference/2). For either ideal
  circular state, tilt is irrelevant and the result is zero.

  Projecting the transmit reference onto the transverse plane gives the
  short-dipole field direction and approximates a general antenna off boresight.
  For unit inputs, projections shorter than sqrt(machine epsilon) are singular
  for this model. Above that cutoff, roundoff amplification from projection
  is of order 1e-8 radians or less.
  """
  def relative_tilt(tx, rx, los, faraday_deg \\ 0.0)
  def relative_tilt({a, _}, {b, _}, _, _) when abs(a) == 1 or abs(b) == 1, do: {:ok, 0.0}

  def relative_tilt({_, tx}, {_, rx}, los, faraday_deg) do
    # Crossing with the LOS rotates both transverse projections by 90 degrees.
    u = Vector3.cross(los, rx)
    v = Vector3.cross(los, tx)

    if min(Vector3.dot(u, u), Vector3.dot(v, v)) <= 2.220446049250313e-16 do
      {:error, :undefined_major_axis}
    else
      {:ok,
       :math.atan2(Vector3.dot(los, Vector3.cross(u, v)), Vector3.dot(u, v)) / @rad + faraday_deg}
    end
  end
end
