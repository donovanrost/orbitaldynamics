defmodule Orbital.Link.Atmosphere.Gas do
  @moduledoc "Statistical oxygen and water-vapour attenuation, ITU-R P.676-13 Annex 2."
  alias Orbital.Link.Atmosphere.Coefficients
  # Spectroscopic parameters from Annex 1, Table 1. All a4 exponents are zero.
  @lines [
    {50.474214, 0.975, 9.651, 6.690, 2.566, 6.850},
    {50.987745, 2.529, 8.653, 7.170, 2.246, 6.800},
    {51.503360, 6.193, 7.709, 7.640, 1.947, 6.729},
    {52.021429, 14.320, 6.819, 8.110, 1.667, 6.640},
    {52.542418, 31.240, 5.983, 8.580, 1.388, 6.526},
    {53.066934, 64.290, 5.201, 9.060, 1.349, 6.206},
    {53.595775, 124.600, 4.474, 9.550, 2.227, 5.085},
    {54.130025, 227.300, 3.800, 9.960, 3.170, 3.750},
    {54.671180, 389.700, 3.182, 10.370, 3.558, 2.654},
    {55.221384, 627.100, 2.618, 10.890, 2.560, 2.952},
    {55.783815, 945.300, 2.109, 11.340, -1.172, 6.135},
    {56.264774, 543.400, 0.014, 17.030, 3.525, -0.978},
    {56.363399, 1331.800, 1.654, 11.890, -2.378, 6.547},
    {56.968211, 1746.600, 1.255, 12.230, -3.545, 6.451},
    {57.612486, 2120.100, 0.910, 12.620, -5.416, 6.056},
    {58.323877, 2363.700, 0.621, 12.950, -1.932, 0.436},
    {58.446588, 1442.100, 0.083, 14.910, 6.768, -1.273},
    {59.164204, 2379.900, 0.387, 13.530, -6.561, 2.309},
    {59.590983, 2090.700, 0.207, 14.080, 6.957, -0.776},
    {60.306056, 2103.400, 0.207, 14.150, -6.395, 0.699},
    {60.434778, 2438.000, 0.386, 13.390, 6.342, -2.825},
    {61.150562, 2479.500, 0.621, 12.920, 1.014, -0.584},
    {61.800158, 2275.900, 0.910, 12.630, 5.014, -6.619},
    {62.411220, 1915.400, 1.255, 12.170, 3.029, -6.759},
    {62.486253, 1503.000, 0.083, 15.130, -4.499, 0.844},
    {62.997984, 1490.200, 1.654, 11.740, 1.856, -6.675},
    {63.568526, 1078.000, 2.108, 11.340, 0.658, -6.139},
    {64.127775, 728.700, 2.617, 10.880, -3.036, -2.895},
    {64.678910, 461.300, 3.181, 10.380, -3.968, -2.590},
    {65.224078, 274.000, 3.800, 9.960, -3.528, -3.680},
    {65.764779, 153.000, 4.473, 9.550, -2.548, -5.002},
    {66.302096, 80.400, 5.200, 9.060, -1.660, -6.091},
    {66.836834, 39.800, 5.982, 8.580, -1.680, -6.393},
    {67.369601, 18.560, 6.818, 8.110, -1.956, -6.475},
    {67.900868, 8.172, 7.708, 7.640, -2.216, -6.545},
    {68.431006, 3.397, 8.652, 7.170, -2.492, -6.600},
    {68.960312, 1.334, 9.650, 6.690, -2.773, -6.650},
    {118.750334, 940.300, 0.010, 16.640, -0.439, 0.079},
    {368.498246, 67.400, 0.048, 16.400, 0.000, 0.000},
    {424.763020, 637.700, 0.044, 16.400, 0.000, 0.000},
    {487.249273, 237.400, 0.049, 16.000, 0.000, 0.000},
    {715.392902, 98.100, 0.145, 16.000, 0.000, 0.000},
    {773.839490, 572.300, 0.141, 16.200, 0.000, 0.000},
    {834.145546, 183.100, 0.145, 14.700, 0.000, 0.000}
  ]

  @doc "Surface specific oxygen attenuation in dB/km from total pressure (hPa), temperature (K) and vapour density (g/m³)."
  def oxygen(f, pressure, temperature, density)
      when is_number(f) and f >= 1 and f <= 1000 and is_number(pressure) and pressure > 0 and
             is_number(temperature) and temperature > 0 and is_number(density) and density >= 0 do
    e = density * temperature / 216.7
    p = pressure - e

    if p <= 0 do
      {:error, :invalid_dry_pressure}
    else
      t = 300 / temperature
      strength = 1.0e-7 * p * t * t * t
      mixing = 1.0e-4 * pressure * :math.pow(t, 0.8)
      width = 1.0e-4 * (p * :math.pow(t, 0.8) + 1.1 * e * t)

      lines =
        Enum.reduce(@lines, 0.0, fn {line, a1, a2, a3, a5, a6}, acc ->
          delta = (a5 + a6 * t) * mixing
          w = :math.sqrt((a3 * width) ** 2 + 2.25e-6)
          shape = fn offset -> (w - delta * offset) / (offset * offset + w * w) end

          acc +
            strength * a1 * :math.exp(a2 * (1 - t)) * f / line *
              (shape.(line - f) + shape.(line + f))
        end)

      d = 5.6e-4 * pressure * :math.pow(t, 0.8)

      continuum =
        f * p * t * t *
          (6.14e-5 / (d * (1 + (f / d) ** 2)) +
             1.4e-12 * p * :math.pow(t, 1.5) / (1 + 1.9e-5 * :math.pow(f, 1.5)))

      {:ok, 0.182 * f * (lines + continuum)}
    end
  rescue
    ArithmeticError -> {:error, :invalid_gas_conditions}
  end

  def oxygen(_, _, _, _), do: {:error, :invalid_gas_conditions}

  @doc "Zenith terms and Annex 2 intermediate values. Surface tuples are {total hPa, K, g/m³}."
  def zenith(f, {p, t, rho}, {pp, tp, rhop}, column, coefficients)
      when is_number(pp) and pp > 0 and is_number(tp) and tp > 0 and is_number(rhop) and rhop >= 0 and
             is_number(column) and column >= 0 do
    with {:ok, {a, b, c, d}, {av, bv, cv, dv}} <- Coefficients.at(coefficients, f),
         {:ok, gamma} <- oxygen(f, p, t, rho) do
      height = a + b * tp + c * pp + d * rhop
      kv = av + bv * rho + cv * t + dv * p

      if height >= 0 and kv >= 0 do
        {:ok, %{height_km: height, kv: kv, oxygen_db: gamma * height, vapour_db: kv * column}}
      else
        {:error, :invalid_gas_conditions}
      end
    end
  rescue
    ArithmeticError -> {:error, :invalid_gas_conditions}
  end

  def zenith(_, _, _, _, _), do: {:error, :invalid_gas_conditions}
end
