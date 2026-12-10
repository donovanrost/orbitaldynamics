defmodule Orbital.Link.Atmosphere.Rain do
  @moduledoc "ITU-R P.838-3 specific attenuation and P.618-14 §2.2.1.1 annual rain statistics."
  @rad :math.pi() / 180
  # P.838-3 Tables 1–4: Gaussian amplitudes, centres and widths in log10(f).
  @kh [
    {-5.3398, -0.10008, 1.13098},
    {-0.35351, 1.26970, 0.45400},
    {-0.23789, 0.86036, 0.15354},
    {-0.94158, 0.64552, 0.16817}
  ]
  @kv [
    {-3.80595, 0.56934, 0.81061},
    {-3.44965, -0.22911, 0.51059},
    {-0.39902, 0.73042, 0.11899},
    {0.50167, 1.07319, 0.27195}
  ]
  @ah [
    {-0.14318, 1.82442, -0.55187},
    {0.29591, 0.77564, 0.19822},
    {0.32177, 0.63773, 0.13164},
    {-5.37610, -0.96230, 1.47828},
    {16.1721, -3.29980, 3.4399}
  ]
  @av [
    {-0.07771, 2.33840, -0.76284},
    {0.56727, 0.95545, 0.54039},
    {-0.20238, 1.14520, 0.26809},
    {-48.2991, 0.791669, 0.116226},
    {48.5833, 0.791459, 0.116479}
  ]
  def prepare(f, tilt, latitude, height_difference, rate, p)
      when is_number(f) and f >= 1 and f <= 55 and is_number(tilt) and is_number(latitude) and
             abs(latitude) <= 90 and is_number(height_difference) and is_number(rate) and
             rate >= 0 and is_number(p) and p >= 0.001 and p <= 5 do
    x = :math.log10(f)
    kh = 10 ** fit(@kh, x, -0.18961, 0.71147)
    kv = 10 ** fit(@kv, x, -0.16398, 0.63297)
    ah = fit(@ah, x, 0.67849, -1.95537)
    av = fit(@av, x, -0.053739, 0.83433)

    {:ok,
     %{
       f: f,
       tilt: :math.cos(2 * @rad * tilt),
       kh: kh,
       kv: kv,
       kah: kh * ah,
       kav: kv * av,
       height: height_difference,
       rate: rate,
       p: p,
       chi: max(0, 36 - abs(latitude)),
       base_exponent: 0.655 + 0.033 * :math.log(p)
     }}
  end

  def prepare(_, _, _, _, _, _), do: {:error, :invalid_rain_inputs}

  defp fit(terms, x, m, c),
    do:
      Enum.reduce(terms, m * x + c, fn {a, b, w}, acc ->
        acc + a * :math.exp(-(((x - b) / w) ** 2))
      end)

  @doc "Slant rain loss in dB with intermediate values from P.618 steps 2–10."
  def evaluate(profile, deg) when is_number(deg) and deg >= 5 and deg <= 90 do
    s = :math.sin(@rad * deg)
    c = :math.cos(@rad * deg)
    {:ok, path(profile, deg, s, c)}
  end

  def evaluate(_, _), do: {:error, :elevation_out_of_range}

  @doc false
  def path(%{height: h, rate: r}, _, _, _) when h <= 0 or r == 0, do: %{loss_db: 0.0}

  def path(v, deg, s, c) do
    projection = c * c * v.tilt
    k = (v.kh + v.kv + (v.kh - v.kv) * projection) / 2
    alpha = (v.kah + v.kav + (v.kah - v.kav) * projection) / (2 * k)
    gamma = k * v.rate ** alpha
    slant = v.height / s
    ground = slant * c

    reduction =
      1 / (1 + 0.78 * :math.sqrt(ground * gamma / v.f) - 0.38 * (1 - :math.exp(-2 * ground)))

    # ζ > θ iff r < 1. This form is also defined at zenith.
    reduced = slant * min(1.0, reduction)

    vertical =
      1 /
        (1 +
           :math.sqrt(s) *
             (31 * (1 - :math.exp(-deg / (1 + v.chi))) * :math.sqrt(reduced * gamma) / (v.f * v.f) -
                0.45))

    effective = reduced * vertical
    a001 = gamma * effective

    beta =
      cond do
        v.p >= 1 or v.chi == 0 -> 0.0
        deg >= 25 -> 0.005 * v.chi
        true -> 0.005 * v.chi + 1.8 - 4.25 * s
      end

    loss =
      a001 * (v.p / 0.01) ** -(v.base_exponent - 0.045 * :math.log(a001) - beta * (1 - v.p) * s)

    %{
      loss_db: loss,
      k: k,
      alpha: alpha,
      slant_km: slant,
      ground_km: ground,
      specific_db_km: gamma,
      reduction: reduction,
      vertical: vertical,
      effective_km: effective,
      a001_db: a001,
      beta: beta
    }
  end
end
