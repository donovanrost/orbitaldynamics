# Run with mix run dev/wave_optics/library.exs from orbital_link.
defmodule UplinkComparison do
  alias Orbital.Link.Optical

  defp profile(s, ground) do
    # Represent a flat slant distance on the library's curved ray. The
    # Jacobian preserves slant strength through each unit-area triangle.
    r = 6_371_000

    for {h, j} <- [
          {198, ground},
          {5188, 4.80e-14},
          {9050, 5.49e-14},
          {12321, 4.42e-14},
          {15707, 1.63e-14},
          {19165, 3.61e-15},
          {22662, 5.65e-16}
        ],
        reduce: [] do
      acc ->
        l = h / s
        z = :math.sqrt(r * r + 2 * r * h + l * l) - r
        a = j * (r * s + l) / (s * (r + z))
        acc ++ [{z - 1, 0}, {z, a}, {z + 1, 0}]
    end
  end

  defp prepare(channel, angle, probability) do
    mode = %{
      channel_bps: 1.0e9,
      net_fraction: 1,
      quantum_efficiency: 1,
      ber: 1.0e-9,
      implementation_db: 0,
      coding_db: 0,
      detector: :homodyne_bpsk
    }

    tx = %{power_w: 1, beam: {:gaussian, angle}, efficiencies: %{}}

    rx = %{
      diameter_m: 0.05,
      obscuration: 0,
      efficiencies: %{},
      signal_efficiencies: %{},
      fov_rad: 0.001,
      filter_nm: 1,
      bodies: %{}
    }

    link = %{
      channel: channel,
      wavelength_m: 1.55e-6,
      bias_rad: 0,
      sigma_rad: 0,
      compensation: {:tracking, 0.01, 0}
    }

    Optical.prepare(tx, rx, link, [mode], %{margin_db: 0, jitter: {:fade, probability}})
  end

  defp db(x), do: 10 * :math.log10(x)

  def run do
    IO.puts("panel,w,mode,probability,mean_db,quantile_db,si,allocation_db")

    for {panel, el, g} <- [
          {10, 10, 2.06e-12},
          {30, 30, 2.06e-12},
          {90, 90, 2.06e-12},
          {"strong", 30, 1.73e-11}
        ],
        w <- [0.025, 0.045, 0.070, 0.095, 0.120, 0.145, 0.170, 0.195, 0.220, 0.245],
        mode <- [:free, :tt, :ao, :perfect],
        prob <- [0.01, 0.001] do
      elevation = el * :math.pi() / 180
      s = :math.sin(elevation)
      control = if mode == :tt, do: :tilt, else: :adaptive

      opts =
        if mode == :free,
          do: [direction: :untracked],
          else: [direction: {:precompensated, control}, gain: :unity]

      angle = 1.55e-6 / (:math.pi() * w)
      model = prepare([profile: profile(s, g)] ++ opts, angle, prob)

      geometry = %{
        time_s: 0,
        range_km: 2000,
        paa_rad: if(mode == :perfect, do: 0, else: 48.481368e-6),
        elevation_rad: elevation,
        background_w: 1.0e-12
      }

      a = Optical.budget(model, geometry)
      mean = (angle / a.long_rad) ** 2
      scale = a.anisoplanatic * a.spreading
      # The uplink allocation is the inverse joint outage CDF.
      quantile = db(a.scintillation_allocation)
      si = a.scintillation_index

      vacuum = 2 * (0.025 * s / (angle * 500_000)) ** 2
      allocation = a.terms.pointing * scale * a.scintillation_allocation

      IO.puts(
        Enum.join(
          [panel, w, mode, prob, db(vacuum * mean), quantile, si, db(allocation / mean)],
          ","
        )
      )
    end
  end
end

UplinkComparison.run()
