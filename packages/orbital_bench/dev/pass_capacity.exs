# From orbital_bench: ERL_FLAGS='+S 1:1' mix run dev/pass_capacity.exs
Code.require_file("../../orbital_link/test/support/orbital/link/pass_example.ex", __DIR__)

defmodule PassCapacityBench do
  alias Orbital.Attitude.PassGeometry
  alias Orbital.Astro.{EarthOrientation, Topocentric}
  alias Orbital.Astro.EarthOrientation.{Parameters, Matrix}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Epoch, Frame, StateVector}
  alias Orbital.Link.{Antenna, Atmosphere, ContactCapacity, PassCapacity, PassExample}
  alias Orbital.Link.Atmosphere.{Coefficients, Site}

  def run do
    contact = PassExample.contact()

    measure("legacy absent evidence", 100_000, fn ->
      Orbital.Link.DownlinkLinkBudget.supported_volume_mb(contact)
    end)

    measure("absent evidence", 100_000, fn -> ContactCapacity.supported_volume_mb(contact) end)

    prepared = PassCapacity.prepare(PassExample.declaration(), PassExample.policy())

    pass =
      PassCapacity.build(
        contact,
        prepared,
        fn t -> PassExample.geometry(500, t / 20) end,
        PassExample.source(),
        PassExample.controls()
      )

    for {label, c} <- [
          {"bare", contact},
          {"pass", Map.put(contact, "downlink_pass_capacity", pass)}
        ] do
      measure("allocate one contact (#{label})", 250, fn ->
        Orbital.Contacts.ContactPlanning.ContactAllocation.allocate_contacts([c], [])
      end)
    end

    {:ok, eop} =
      Parameters.new(%{
        ut1_utc_s: 0.0,
        xp_arcsec: 0,
        yp_arcsec: 0,
        dx_mas: 0,
        dy_mas: 0,
        lod_s: 0
      })

    rotation = fn t ->
      {:ok, r} = EarthOrientation.rotation(Epoch.new!(t, :utc), eop)
      Matrix.multiply(r.from_tirs, r.to_tirs)
    end

    measure("exact Earth orientation", 50, fn -> rotation.(300) end)
    # Frozen celestial pole, constant spin and a spherical Earth for the comparison passes.
    earth = fn t -> Matrix.rz(7.292115e-5 * (t - 300)) end

    state_at = fn t ->
      radius = 6878
      omega = :math.sqrt(398_600.4418 / radius ** 3)
      phase = omega * (t - 300)
      {c, s} = {:math.cos(phase), :math.sin(phase)}

      state =
        StateVector.new!(
          {radius * c, radius * s, 0},
          {-omega * radius * s, omega * radius * c, 0},
          Epoch.new!(t, :tt),
          Frame.gcrf()
        )

      {state, %Prepared{matrix: earth.(t)}}
    end

    # Keep the reference continuous through culmination, clear of the az-el keyhole.
    lat = :math.pi() / 180
    site = Topocentric.prepare({6378 * :math.cos(lat), 0, 6378 * :math.sin(lat)}, 1, 0)

    for {label, attitude, hz, gain, beam} <- [
          {"S", :nadir_fixed, 2.2e9, 6, 80},
          {"X", :station_tracking, 8.2e9, 20, 12}
        ] do
      geometry = PassGeometry.sampler(site, state_at, attitude, :tracking)
      measure("#{label} geometry with spin", 10000, fn -> geometry.(250) end)
      d = PassExample.declaration()
      isotropic = PassCapacity.prepare(d, PassExample.policy())
      sample = geometry.(250)
      measure("isotropic kernel", 50000, fn -> PassCapacity.sample(isotropic, sample) end)
      d = declaration(hz, gain, beam)
      p = PassCapacity.prepare(d, PassExample.policy())
      measure("#{label} polarized", 20000, fn -> PassCapacity.sample(p, sample) end)

      p = with_atmosphere(d)

      measure("#{label} polarized + atmosphere", 20000, fn -> PassCapacity.sample(p, sample) end)

      {reference_bits, reference_clock} = PassExample.dense_capacity(p, geometry, 0.05)

      IO.puts(
        "#{label} midpoint reference: #{reference_bits} bits at #{reference_clock} symbols/s"
      )

      for step <- [10, 1, 0.05] do
        controls = Map.put(PassExample.controls(), "max_step_s", step)

        pass = fn ->
          PassCapacity.build(
            contact,
            p,
            geometry,
            %{PassExample.source() | "attitude" => Atom.to_string(attitude)},
            controls
          )
        end

        a = pass.()
        [segment | _] = a["segments"]
        bound = length(a["segments"]) * 2 * 0.051 * segment["information_rate_bps"]

        unless a["symbol_rate_sps"] == reference_clock and
                 abs(a["supported_bits"] - reference_bits) <= bound,
               do: raise("capacity differs from midpoint reference")

        IO.puts(
          "#{label} step #{step}: #{a["evaluation_count"]} samples, #{a["supported_bits"]} bits"
        )

        measure("complete pass", if(step < 1, do: 2, else: 20), pass)
      end
    end
  end

  def declaration(hz, gain, beam) do
    d = PassExample.declaration()
    d = %{d | frequency_hz: hz, transmit_power_w: 0.8}
    d = put_in(d.spacecraft.pattern, Antenna.gaussian(gain, beam, -25))
    d = put_in(d.ground.pattern, Antenna.gaussian(12, 30, -20))
    d = put_in(d.spacecraft.polarization, 0.6)
    put_in(d.ground.polarization, 0.4)
  end

  def with_atmosphere(d) do
    PassCapacity.prepare(
      Map.merge(d, %{atmosphere: profile(d.frequency_hz), noise: {:sky, 150, 0.8}}),
      PassExample.policy()
    )
  end

  defp profile(hz) do
    grid = Enum.map(2..700, &(&1 / 2))
    rows = fn fs, cs -> Enum.map_join(fs, "\n", &"#{&1} #{cs}") end

    {:ok, tables} =
      Coefficients.parse(
        rows.(Enum.sort([118.75 | grid]), "1.0 0.01 0.001 0.0001"),
        rows.(grid, "0.007 0.0001 0.0 0.0"),
        "synthetic benchmark"
      )

    {:ok, site} =
      Application.app_dir(:orbital_link, "priv/examples/atmosphere/synthetic_site.json")
      |> File.read!()
      |> Site.parse()

    {:ok, p} =
      Atmosphere.prepare(
        site,
        %{
          frequency_ghz: hz / 1.0e9,
          polarization: :circular,
          antenna_diameter_m: 1,
          antenna_efficiency: 0.65,
          scintillation: if(hz < 4.0e9, do: :omitted, else: :modelled)
        },
        0.1,
        tables
      )

    p
  end

  defp measure(label, n, f) do
    f.()

    times =
      for _ <- 1..5 do
        {us, :ok} = :timer.tc(fn -> Enum.each(1..n, fn _ -> f.() end) end)
        us / n
      end

    IO.puts("#{label}: #{Enum.at(Enum.sort(times), 2)} µs")
  end
end

if "--physical" in System.argv() do
  Code.require_file("../test/support/orbital/bench/physical_pass.ex", __DIR__)
  Code.require_file("physical_pass_capacity.exs", __DIR__)
  PhysicalPassCapacityBench.run()
else
  PassCapacityBench.run()
end
