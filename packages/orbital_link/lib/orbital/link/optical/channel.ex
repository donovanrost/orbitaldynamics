defmodule Orbital.Link.Optical.Channel do
  @moduledoc """
  Atmospheric inputs for `Orbital.Link.Optical.prepare/5`. Supply a keyword list as
  `link.channel`. Heights are metres, turbulence is in m^(-2/3) and extinction
  inputs are optical depths. See the package README for definitions.
  """
  import :math, only: [exp: 1, log: 1, pow: 2, sqrt: 1]
  alias Orbital.Foundation.Arguments
  # ITU-R P.1622-1 Annex 2, Tables 3 and 4. Wavelength in micrometres.
  @scatter [
    {0.50, 6.735e-31, 0.167},
    {0.55, 4.563e-31, 0.158},
    {0.60, 3.202e-31, 0.150},
    {0.65, 2.313e-31, 0.142},
    {0.70, 1.713e-31, 0.135},
    {0.80, 9.989e-32, 0.127},
    {0.90, 6.212e-32, 0.120},
    {1.06, 3.320e-32, 0.113},
    {1.26, 1.600e-32, 0.108},
    {1.67, 5.210e-33, 0.098},
    {2.17, 1.800e-33, 0.085},
    {3.50, 2.681e-34, 0.070},
    {4.00, 1.571e-34, 0.063}
  ]
  @aerosol {2.0e8, 8.7e7, 3.8e7, 1.6e7, 7.2e6, 3.1e6, 1.3e6, 4.0e5, 1.4e5, 5.0e4, 2.6e4, 2.3e4,
            2.1e4, 2.3e4, 2.5e4, 4.1e4, 6.7e4, 7.3e4, 8.0e4, 9.0e4, 8.6e4, 8.2e4, 8.0e4, 7.6e4,
            5.2e4, 3.6e4, 2.5e4, 2.4e4, 2.2e4, 2.0e4, 1.9e4}
  @air {2.548e25, 2.312e25, 2.093e25, 1.891e25, 1.704e25, 1.532e25, 1.373e25, 1.227e25, 1.093e25,
        9.713e24, 8.599e24, 7.586e24, 6.487e24, 5.544e24, 4.739e24, 4.050e24, 3.462e24, 2.959e24,
        2.530e24, 2.163e24, 1.849e24, 1.574e24, 1.341e24, 1.144e24, 9.760e23, 8.335e23, 7.123e23,
        6.092e23, 5.214e23, 4.466e23, 3.848e23}
  @doc false
  def prepare(opts, w, d, obscuration, beam) do
    opts =
      Keyword.validate!(opts, [
        :direction,
        :gain,
        :background_max_w,
        scintillation: :weak,
        altitude_m: 0,
        telescope_m: 0,
        profile: :hv57,
        extinction: :standard,
        absorption: 0,
        phase: nil
      ])

    site = num(opts[:altitude_m], 0, 10000)
    h = num(opts[:telescope_m], 0, 1000)

    {mode, diameter, phase} =
      case Keyword.fetch!(opts, :direction) do
        :downlink ->
          if Keyword.has_key?(opts, :gain),
            do: raise(ArgumentError, "gain requires precompensation")

          c =
            case opts[:phase] do
              nil -> 0.0
              :none -> 0.0
              {:residual, c} -> num(c, 0, 10)
            end

          {0, d, c}

        dir when dir in [:untracked, {:precompensated, :adaptive}, {:precompensated, :tilt}] ->
          unless match?({:gaussian, _}, beam) and is_nil(opts[:phase]),
            do:
              raise(ArgumentError, "uplink requires a Gaussian beam and no receiver phase option")

          if dir == :untracked and Keyword.has_key?(opts, :gain),
            do: raise(ArgumentError, "gain requires precompensation")

          mode =
            case dir do
              :untracked -> 1
              {:precompensated, :adaptive} -> 2
              {:precompensated, :tilt} -> 3
            end

          {mode, d, 0.0}

        _ ->
          raise ArgumentError, "invalid channel direction"
      end

    {tau, scale} =
      case opts[:absorption] do
        {tau, scale} -> {tau, num(scale, 100, 50000)}
        tau -> {tau, 8000}
      end

    %{
      mode: mode,
      scintillation:
        case opts[:scintillation] do
          :weak -> 0
          {:extended_rytov, :lognormal} when mode == 0 -> 1
          {:extended_rytov, :gamma_gamma} when mode == 0 -> 2
          _ -> raise ArgumentError, "invalid scintillation law for channel direction"
        end,
      unity:
        case Keyword.get(opts, :gain, :minimum_variance) do
          :unity -> true
          :minimum_variance -> false
          _ -> raise ArgumentError, "invalid precompensation gain"
        end,
      diameter: diameter,
      obscuration: obscuration,
      phase: phase,
      wavelength: w,
      radius: 6_371_000.0 + site + h,
      turbulence: profile(opts[:profile], site, h),
      extinction:
        extinction(opts[:extinction], site + h, w * 1.0e6) ++
          exponential(0, num(tau, 0, 100), scale, 0),
      background: if(opts[:background_max_w], do: num(opts[:background_max_w], 0, 1.0e10))
    }
  end

  defp num(x, a, b), do: Arguments.number!(x, :channel, a, b)
  defp profile(:hv57, site, h), do: profile({:hv, 21, 1.7e-14, :ground}, site, h)

  defp profile({:hv, wind, c, ref}, site, h) when ref in [:ground, :msl] do
    v =
      case wind do
        {:ground, g} ->
          g = num(g, 0, 100)
          sqrt(g * g + 33.11 * g + 360.31)

        x ->
          num(x, 0, 150)
      end

    c = num(c, 0, 1.0e-10)
    base = if ref == :ground, do: 0, else: site

    edges = [
      h,
      h + 50,
      h + 150,
      h + 400,
      h + 1000,
      h + 2000,
      h + 4000,
      h + 8000,
      h + 12000,
      h + 16000,
      20000
    ]

    integrate(
      edges,
      fn z ->
        x = z + base

        8.148e-56 * v * v * pow(x, 10) * exp(-x / 1000) + 2.7e-16 * exp(-x / 1500) +
          c * exp(-x / 100)
      end,
      h
    )
  end

  defp profile(rows, _, h) when is_list(rows) and length(rows) >= 2 do
    rows = Enum.map(rows, fn {z, c} -> {num(z, 0, 100_000), num(c, 0, 1.0e-10)} end)

    Enum.flat_map(Enum.chunk_every(rows, 2, 1, :discard), fn [{a, u}, {b, v}] ->
      if b <= a, do: raise(ArgumentError, "profile heights must increase")

      if b <= h do
        []
      else
        n = if min(u, v) > 0, do: max(1, ceil(abs(log(u) - log(v)) / 4)), else: 1
        edges = for i <- 0..n, do: max(a, h) + (b - max(a, h)) * i / n

        integrate(
          edges,
          fn z ->
            t = (z - a) / (b - a)
            if min(u, v) == 0, do: u + (v - u) * t, else: geometric(u, v, t)
          end,
          h
        )
      end
    end)
  end

  defp profile(_, _, _), do: raise(ArgumentError, "expected HV or ordered profile pairs")

  defp extinction({:depths, ref, {m, hm}, {a, ha}}, alt, _) do
    delta = alt - num(ref, 0, 10000)

    exponential(delta, num(m, 0, 100), num(hm, 100, 50000), 0) ++
      exponential(delta, num(a, 0, 100), num(ha, 100, 50000), 1)
  end

  defp extinction(model, alt, w) do
    w = num(w, 0.5, 4)

    [{x, r, a}, {y, s, b}] =
      Enum.find(Enum.chunk_every(@scatter, 2, 1, :discard), fn [{x, _, _}, {y, _, _}] ->
        x <= w and w <= y
      end)

    sigma = geometric(r, s, (w - x) / (y - x))

    beta =
      case model do
        :standard -> geometric(a, b, log(w / x) / log(y / x))
        {:visibility_km, v} -> kim(w, num(v, 0.01, 1000))
      end

    for i <- floor(alt / 1000)..29 do
      l = max(alt, i * 1000)
      r = (i + 1) * 1000
      t = 0.5 * (1 + l / 1000 - i)
      density = fn table -> elem(table, i) * (1 - t) + elem(table, i + 1) * t end
      {l - alt, r - alt, sigma * density.(@air), beta * density.(@aerosol) / 2.0e11}
    end
  end

  defp geometric(a, b, t), do: exp(log(a) * (1 - t) + log(b) * t)
  # Kim, McArthur and Korevaar, eq. 9. Optical depth per kilometre.
  defp kim(w, v) do
    q =
      cond do
        v > 50 -> 1.6
        v > 6 -> 1.3
        v > 1 -> 0.16 * v + 0.34
        v > 0.5 -> v - 0.5
        true -> 0.0
      end

    3.912 / v * pow(w / 0.55, -q)
  end

  defp exponential(_, tau, _, _) when tau == 0, do: []

  defp exponential(delta, tau, h, kind) do
    for i <- 0..159 do
      a = i / 8
      b = (i + 1) / 8
      beta = tau * exp(-delta / h) * (exp(-a) - exp(-b)) / ((b - a) * h)
      if kind == 0, do: {a * h, b * h, beta, 0.0}, else: {a * h, b * h, 0.0, beta}
    end
  end

  # Eight-point Gauss-Legendre on sqrt(height above telescope) resolves the
  # fractional powers in the moments without sampling a singular endpoint.
  @rule [
    {0.1834346424956498, 0.3626837833783620},
    {0.525532409916329, 0.3137066458778873},
    {0.7966664774136267, 0.2223810344533745},
    {0.9602898564975363, 0.1012285362903763}
  ]
  defp integrate(edges, f, h) do
    for [l, r] <- Enum.chunk_every(edges, 2, 1, :discard), {x, w} <- @rule, sign <- [-1, 1] do
      a = sqrt(l - h)
      b = sqrt(r - h)
      t = (a + b + sign * x * (b - a)) / 2
      {t * t, w * t * (b - a) * f.(h + t * t)}
    end
  end
end
