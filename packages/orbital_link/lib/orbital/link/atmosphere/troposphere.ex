defmodule Orbital.Link.Atmosphere.Troposphere do
  @moduledoc "Cloud liquid water, surface wet refractivity and tropospheric scintillation."
  @doc "P.840-9 eqs. 2–10 and 14, liquid mass absorption coefficient in dB/(kg/m²)."
  def liquid_coefficient(f) when is_number(f) and f >= 1 and f <= 200 do
    t = 300 / 273.75 - 1
    e0 = 77.66 + 103.3 * t
    e1 = 0.0671 * e0
    fp = 20.20 - 146 * t + 316 * t * t
    x = f / fp
    y = x / 39.8
    u = (e0 - e1) / (1 + x * x)
    v = (e1 - 3.52) / (1 + y * y)
    imaginary = x * u + y * v
    real = u + v + 3.52
    kl = 0.819 * f * imaginary / (imaginary ** 2 + (2 + real) ** 2)

    {:ok,
     kl *
       (0.1522 * :math.exp(-((f + 23.9589) ** 2) / 3299.1) +
          11.51 * :math.exp(-((f - 219.2096) ** 2) / 2.7595e6) - 10.4912)}
  end

  def liquid_coefficient(_), do: {:error, :frequency_out_of_range}

  @doc "P.453-14 wet refractivity from humidity referenced to liquid water, °C, % and hPa."
  def wet_refractivity(t, h, p)
      when is_number(t) and t >= -40 and t <= 50 and is_number(h) and h >= 0 and h <= 100 and
             is_number(p) and p > 0 do
    enhancement = 1 + 1.0e-4 * (7.2 + p * (0.032 + 5.9e-6 * t * t))
    e = enhancement * 6.1121 * :math.exp((18.678 - t / 234.5) * t / (t + 257.14)) * h / 100
    tk = t + 273.15
    {:ok, (72 + 3.75e5 / tk) * e / tk}
  end

  def wet_refractivity(_, _, _), do: {:error, :invalid_humidity_conditions}

  @doc "P.618-14 §2.4.1, elevation-independent factors for scintillation."
  def scintillation(f, nwet, diameter, efficiency, p)
      when is_number(f) and f >= 4 and f <= 55 and is_number(nwet) and nwet >= 0 and
             is_number(diameter) and diameter > 0 and is_number(efficiency) and efficiency > 0 and
             efficiency <= 1 and is_number(p) and p >= 0.01 and p <= 50 do
    logp = :math.log10(p)
    factor = ((-0.061 * logp + 0.072) * logp - 1.71) * logp + 3
    sigma_ref = 0.0036 + 1.0e-4 * nwet

    {:ok,
     %{
       x_scale: 1.22 * diameter * diameter * efficiency * f,
       sigma_scale: sigma_ref * f ** (7 / 12),
       factor: factor,
       sigma_ref: sigma_ref
     }}
  end

  def scintillation(_, _, _, _, _), do: {:error, :invalid_scintillation_inputs}

  @doc false
  def scintillation_path(profile, s) do
    length = 2000 / (:math.sqrt(s * s + 2.35e-4) + s)
    x = profile.x_scale / length

    g =
      if x >= 7 do
        0.0
      else
        squared =
          3.86 * (x * x + 1) ** (11 / 12) * :math.sin(11 / 6 * :math.atan2(1, x)) -
            7.08 * x ** (5 / 6)

        :math.sqrt(max(0.0, squared))
      end

    sigma = profile.sigma_scale * g / s ** 1.2
    %{length_m: length, x: x, g: g, sigma: sigma, loss_db: profile.factor * sigma}
  end
end
