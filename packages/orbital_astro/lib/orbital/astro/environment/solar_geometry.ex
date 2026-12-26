defmodule Orbital.Astro.Environment.SolarGeometry do
  @moduledoc "Prepared geocentric geometric Sun and optional Moon in EME2000, with TDB coverage."
  alias Orbital.Astro.Environment.{AnalyticSun, Ephemeris, EphemerisTime, Shadow, StagePositions}
  alias Orbital.Foundation.{Arguments, LeapSeconds}

  def prepare(
        opts,
        %{name: :earth, equatorial_radius_km: radius},
        %{frame: %{orientation: :j2000, center: :earth}, epoch: epoch},
        stop
      ) do
    sun = Keyword.get(opts, :sun, %AnalyticSun{})
    moon = Keyword.get(opts, :moon)

    p = %{
      sun: sun,
      moon: moon,
      earth_radius_km: radius,
      scale: epoch.scale,
      leap_seconds: opts[:leap_seconds]
    }

    with true <- is_nil(p.leap_seconds) or is_struct(p.leap_seconds, LeapSeconds.Handle),
         true <- valid?(sun, 10) and (is_nil(moon) or valid?(moon, 301)),
         true <- Arguments.finite_number?(radius) and radius > 0,
         :ok <- validate_span(p, Orbital.Foundation.Epoch.to_seconds(epoch), stop) do
      {:ok, p}
    else
      false -> {:error, :invalid_solar_geometry}
      error -> error
    end
  end

  def prepare(_, _, _, _), do: {:error, :ephemeris_frame_or_origin_mismatch}

  defp valid?(
         %Orbital.Astro.Environment.TabulatedSun{target: 10, observer: 399, axes: :eci_j2000},
         10
       ),
       do: true

  defp valid?(%AnalyticSun{target: 10, observer: 399, axes: :eci_j2000}, 10), do: true
  defp valid?(%Ephemeris{target: target, observer: 399, axes: :eci_j2000}, target), do: true

  defp valid?(_, _), do: false

  def handles(p), do: if(p.moon, do: [p.sun, p.moon], else: [p.sun])

  def validate_span(p, start, stop) do
    with :ok <- EphemerisTime.continuous_span(p.scale, start, stop, p.leap_seconds),
         lo when is_number(lo) <- EphemerisTime.tdb(start, p.scale, p.leap_seconds),
         hi when is_number(hi) <- EphemerisTime.tdb(stop, p.scale, p.leap_seconds) do
      Enum.reduce_while(handles(p), :ok, fn h, :ok ->
        cond do
          lo < h.lo -> {:halt, {:error, {:outside_ephemeris_coverage, h.target, h.observer, lo}}}
          hi > h.hi -> {:halt, {:error, {:outside_ephemeris_coverage, h.target, h.observer, hi}}}
          true -> {:cont, :ok}
        end
      end)
    end
  end

  def binding(p) do
    %{
      scale: p.scale,
      leap_seconds_sha256: if(p.scale == :utc, do: LeapSeconds.dataset(p.leap_seconds).sha256),
      positions:
        Enum.map(
          handles(p),
          &Ephemeris.describe_source(Map.take(&1, [:identity, :observer, :axes, :target]), &1)
        ),
      earth_radius_km: p.earth_radius_km,
      sun_radius_km: Shadow.sun_radius_km(),
      moon_radius_km: Shadow.moon_radius_km(),
      occulters: if(p.moon, do: [:earth, :moon], else: [:earth])
    }
  end

  def positions(p, t, stage) do
    with tdb when is_number(tdb) or tdb == :prepared <-
           StagePositions.time(t, p.scale, stage, p.leap_seconds),
         {_, _, _} = sun <- StagePositions.position(Map.get(p, :sun_slot, p.sun), tdb, stage) do
      earth = {{0.0, 0.0, 0.0}, p.earth_radius_km}

      if p.moon do
        with {_, _, _} = moon <-
               StagePositions.position(Map.get(p, :moon_slot, p.moon), tdb, stage),
             do: {:ok, sun, [earth, {moon, Shadow.moon_radius_km()}]}
      else
        {:ok, sun, [earth]}
      end
    end
  end
end
