defmodule Orbital.Coverage.Truth do
  @moduledoc false
  alias Orbital.Astro.{Constellation, Propagators.J2, Environment.AnalyticSun}
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Foundation.{CentralBody, Ellipsoid, Epoch, Frame, StateVector, Vector3}
  import Vector3
  @earth CentralBody.earth()
  @frame Frame.earth_inertial_j2000()
  @rad :math.pi() / 180

  def design(n, inc \\ 53) do
    %{
      "shells" => [
        %{
          "id" => "a",
          "type" => "walker_delta",
          "altitude_km" => 1000,
          "inclination_deg" => inc,
          "total" => n,
          "planes" => if(n == 1, do: 1, else: 3),
          "phasing" => if(n == 1, do: 0, else: 1),
          "raan_deg" => 0,
          "phase_deg" => 0
        }
      ]
    }
  end

  def matrix(timeline, t) do
    {:ok, r} = Timeline.rotation_at(timeline, Epoch.new!(t, :utc), @frame)
    Matrix.multiply(r.from_tirs, r.to_tirs)
  end

  defp unit(v), do: scale(v, 1 / norm(v))

  # Independent one-second RK4 trajectories. Build the union directly from
  # Boolean snapshots and place each edge halfway between samples.
  def intervals(n, points, sensor, duration) do
    epoch = Epoch.new!(0, :utc)
    {:ok, timeline} = Timeline.prepare(:nominal, epoch, Epoch.new!(duration, :utc))
    {members, _} = Constellation.expand!(design(n), n, {1, 0, 0}, 365.2422 * 86400)

    states =
      for m <- members do
        s = m["initial_state"]

        StateVector.new!(
          List.to_tuple(s["position_km"]),
          List.to_tuple(s["velocity_km_s"]),
          epoch,
          @frame
        )
      end

    sites = Enum.map(points, fn [lat, lon] -> Ellipsoid.site(Ellipsoid.wgs84(), lat, lon, 0) end)

    {_, rows} =
      Enum.reduce(0..duration, {states, List.duplicate([], length(points))}, fn t,
                                                                                {previous, rows} ->
        current =
          if t == 0,
            do: previous,
            else:
              Enum.map(previous, fn s ->
                {:ok, v} = J2.coast(s, @earth, 1, 1)
                v
              end)

        m = matrix(timeline, t)

        fixed =
          for state <- current do
            r = Matrix.rotate(m, state.position_km)
            v = Matrix.rotate(m, state.velocity_km_s)
            z = unit(scale(r, -1))
            y = unit(cross(z, v))
            {r, cross(y, z), y, z}
          end

        {:ok, sun, _} = AnalyticSun.geometry(Epoch.new!(t, :utc), :earth, :eci_j2000)
        light = Matrix.rotate(m, sun)

        updated =
          Enum.zip_with(sites, rows, fn {up, p}, spans ->
            hit =
              Enum.any?(fixed, fn {r, x, y, z} ->
                ray = subtract(p, r)
                range = norm(ray)

                -dot(ray, up) >= range * :math.sin(Map.get(sensor, "min_elevation_deg", 0) * @rad) and
                  range <= Map.get(sensor, "max_range_km", 1.0e9) and
                  dot(light, up) >= :math.sin(Map.get(sensor, "min_sun_deg", -90) * @rad) and
                  :math.atan2(norm(cross(z, ray)), dot(ray, z)) <=
                    Map.get(sensor, "half_angle_deg", Map.get(sensor, "max_off_nadir_deg", 90)) *
                      @rad and
                  abs(:math.atan2(dot(ray, x), dot(ray, z))) <=
                    Map.get(sensor, "along_deg", 90) * @rad and
                  abs(:math.atan2(dot(ray, y), dot(ray, z))) <=
                    Map.get(sensor, "across_deg", 90) * @rad
              end)

            case {hit, spans} do
              {true, [[a, b] | rest]} when b == t - 1 -> [[a, t] | rest]
              {true, _} -> [[t, t] | spans]
              _ -> spans
            end
          end)

        {current, updated}
      end)

    for row <- rows do
      for [a, b] <- Enum.reverse(row), do: [max(0, a - 0.5), min(duration, b + 0.5)]
    end
  end
end
