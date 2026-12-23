defmodule Orbital.Bench.PhysicalPass do
  @moduledoc false
  alias Orbital.Attitude.PassGeometry
  alias Orbital.Astro.{FrameTransform, Topocentric}
  alias Orbital.Astro.EarthOrientation.{Series, Timeline}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite}
  alias Orbital.Link.{PassCapacity, PassExample}

  @day_start (61328 - 51544.5) * 86400
  @radius 6878
  @motion :math.sqrt(398_600.4418 / @radius ** 3)
  @rad :math.pi() / 180

  def epoch(t), do: Epoch.new!(@day_start + t, :utc)
  def offset(epoch), do: Epoch.to_seconds(epoch) - @day_start

  def series do
    path = Application.app_dir(:orbital_astro, "priv/reference_data/finals2000A.daily")
    {:ok, series} = Series.parse(File.read!(path))
    series
  end

  def timeline(series) do
    {:ok, timeline} = Timeline.prepare(series, epoch(0), epoch(86400))
    timeline
  end

  def orbit(plane, slot, inclination) do
    node = plane * 90 * @rad
    {cn, sn} = {:math.cos(node), :math.sin(node)}
    {ci, si} = {:math.cos(inclination * @rad), :math.sin(inclination * @rad)}

    fn t ->
      phase = slot * 60 * @rad + @motion * (t - 300)
      {c, s} = {:math.cos(phase), :math.sin(phase)}
      v = @radius * @motion

      StateVector.new!(
        {@radius * (cn * c - sn * ci * s), @radius * (sn * c + cn * ci * s), @radius * si * s},
        {v * (-cn * s - sn * ci * c), v * (-sn * s + cn * ci * c), v * si * c},
        epoch(t),
        Frame.gcrf()
      )
    end
  end

  def reference_site(exact) do
    at = orbit(0, 0, 0)
    state = at.(300)
    {:ok, transform} = FrameTransform.prepare(state.frame, Frame.itrf(), state.epoch, exact)
    {x, y, z} = Prepared.position(transform, state.position_km)
    lat = :math.atan2(z, :math.sqrt(x * x + y * y)) / @rad + 1
    lon = :math.atan2(y, x) / @rad
    SurfaceSite.new!("gs_1", lat, lon, minimum_elevation_deg: 5)
  end

  def geometry(station, at, timeline, attitude) do
    site = Topocentric.prepare(station, CentralBody.earth())
    PassGeometry.oriented_sampler(site, at, timeline, attitude, :tracking)
  end

  def build(contact, config, geometry, timeline, attitude, step) do
    method =
      case timeline.cip do
        :exact -> "exact"
        table -> "lagrange-5/#{table.step_s}/tt=#{table.first_tt_s}"
      end

    source = %{
      "state" =>
        "circular/#{contact["spacecraft_id"]}/#{timeline.source.provenance.sha256}/#{timeline.source.provenance.column_set}/#{timeline.predicted}/#{method}",
      "station" => contact["ground_station_id"],
      "attitude" => Atom.to_string(attitude)
    }

    PassCapacity.build(contact, config, geometry, source, %{
      PassExample.controls()
      | "max_step_s" => step
    })
  end

  def differences(a, b) do
    true = a["symbol_rate_sps"] == b["symbol_rate_sps"] and a["status"] == b["status"]
    true = length(a["segments"]) == length(b["segments"])

    edges =
      for {s, t} <- Enum.zip(a["segments"], b["segments"]),
          k <- ~w(closure_start_s starts_at_s ends_at_s),
          do: abs(s[k] - t[k])

    dwell = Enum.zip_with(a["elevation_dwell_s"], b["elevation_dwell_s"], &abs(&1 - &2))
    ma = a["observed_margin_db"]
    mb = b["observed_margin_db"]
    true = Map.keys(ma) == Map.keys(mb)
    margin = for k <- ~w(minimum_db maximum_db), Map.has_key?(ma, k), do: abs(ma[k] - mb[k])
    bits = abs(a["supported_bits"] - b["supported_bits"])
    tol = a["controls"]["time_tolerance_s"]
    true = bits <= Enum.sum(for s <- a["segments"], do: 2 * tol * s["information_rate_bps"])

    diff = %{
      bits: bits,
      crossing_s: Enum.max([0 | edges]),
      dwell_s: Enum.max(dwell),
      margin_db: Enum.max([0 | margin])
    }

    unless diff.crossing_s <= tol and diff.dwell_s <= 1.0e-6 and diff.margin_db <= 1.0e-9,
      do: raise("pass mismatch #{inspect(diff)}")

    diff
  end
end
