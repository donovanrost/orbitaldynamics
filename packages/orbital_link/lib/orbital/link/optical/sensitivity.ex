defmodule Orbital.Link.Optical.Sensitivity do
  @moduledoc false
  alias Orbital.Foundation.Arguments
  alias Orbital.Link.Optical.Native
  @charge 1.602176634e-19

  def prepare(mode, photon, maximum) do
    rate = number(mode.channel_bps, :channel_bps, 1, 1.0e15)
    net = number(mode.net_fraction, :net_fraction, 1.0e-9, 1)
    loss = number(mode.implementation_db, :implementation_db, 0, 100)
    gain = number(mode.coding_db, :coding_db, 0, 100)
    factor = :math.pow(10, (loss - gain) / 10)

    {table, cap} =
      case mode.detector do
        {:curve, points} ->
          {curve(points, maximum), nil}

        detector ->
          ber = number(mode.ber, :ber, 1.0e-12, 0.1)
          energy = photon / number(mode.quantum_efficiency, :quantum_efficiency, 1.0e-9, 1)
          solve(detector, rate, ber, energy, maximum)
      end

    %{rate: rate * net, cap: cap, table: Enum.map(table, fn {x, y} -> {x, y * factor} end)}
  end

  defp curve(value, _) when is_number(value),
    do: [{0.0, number(value, :required_w, 1.0e-30, 1.0e10)}]

  defp curve(points, maximum) when is_list(points) do
    table =
      Enum.map(points, fn {x, y} ->
        {number(x, :background_w, 0, 1.0e15), number(y, :required_w, 1.0e-30, 1.0e10)}
      end)

    unless length(table) >= 2 and elem(hd(table), 0) == 0 and elem(List.last(table), 0) >= maximum and
             Enum.all?(Enum.chunk_every(table, 2, 1, :discard), fn [{x, y}, {u, v}] ->
               x < u and y <= v
             end),
           do: raise(ArgumentError, "curve must increase from zero through maximum background")

    table
  end

  defp solve(kind, rate, ber, energy, _) when kind in [:homodyne_bpsk, :heterodyne_bpsk, :dpsk] do
    photons =
      case kind do
        :homodyne_bpsk -> q(ber) * q(ber) / 4
        :heterodyne_bpsk -> q(ber) * q(ber) / 2
        :dpsk -> -:math.log(2 * ber)
      end

    {[{0.0, photons * rate * energy}], nil}
  end

  defp solve({:counting, m, dark}, rate, ber, energy, maximum) do
    unless m in [1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024],
      do: raise(ArgumentError, "expected 1 for OOK or a power of two up to 1024 for PPM")

    bits = if m == 1, do: 1, else: :math.log2(m)
    slot = bits / (rate * m)
    dark = number(dark, :dark_hz, 0, 1.0e15) * slot
    bg = maximum * slot / energy

    if dark > 32, do: raise(ArgumentError, "dark counts exceed 32 counts per slot")
    cap = (32 - dark) * energy / slot

    scale = if m == 1, do: 0.5, else: 1 / m

    table =
      for {x, y} <- Native.counting(m, ber, dark, min(bg, 32 - dark)),
          do: {x * energy / slot, y * scale * energy / slot}

    {table, cap}
  end

  defp solve({:apd_ook, p}, rate, ber, energy, maximum) do
    mult = number(p.gain, :gain, 1, 1.0e5)
    k = number(p.ionization_ratio, :ionization_ratio, 0, 1)
    f = k * mult + (1 - k) * (2 - 1 / mult)
    bandwidth = rate * number(p.bandwidth_ratio, :bandwidth_ratio, 1.0e-6, 100)
    r = @charge * mult / energy
    dark = number(p.dark_a, :dark_a, 0, 1)
    thermal = number(p.thermal_a_sqrt_hz, :thermal_a_sqrt_hz, 0, 1)
    u = 1 / (number(p.extinction_ratio, :extinction_ratio, 1.000001, 1.0e15) - 1)
    c = 2 * @charge * mult * f * bandwidth
    q = q(ber)
    # With x = I1-I0 and I0 = u*x the two noise variances differ by c*x.
    # Rationalizing the Q equation gives its unique positive root.
    solve = fn bg ->
      v = c * (mult * dark + r * bg) + thermal * thermal * bandwidth
      x = c * q * q * (1 + 2 * u) + 2 * q * :math.sqrt(v + c * c * q * q * u * (1 + u))
      (0.5 + u) * x / r
    end

    points = if maximum == 0, do: [], else: for(i <- -640..0, do: maximum * :math.pow(2, i / 8))
    {for(b <- [0.0 | points], do: {b, solve.(b)}), nil}
  end

  defp q(ber) do
    {lo, hi} =
      Enum.reduce(1..55, {0.0, 10.0}, fn _, {a, b} ->
        x = (a + b) / 2
        if :math.erfc(x / :math.sqrt(2)) / 2 > ber, do: {x, b}, else: {a, x}
      end)

    (lo + hi) / 2
  end

  defp number(x, key, a, b), do: Arguments.number!(x, key, a, b)
end
