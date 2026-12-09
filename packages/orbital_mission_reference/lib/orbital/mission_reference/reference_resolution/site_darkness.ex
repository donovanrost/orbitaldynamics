defmodule Orbital.MissionReference.ReferenceResolution.SiteDarkness do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.Reflector.Models.Illumination

  def key(lat, lon, angle), do: {lat * 1.0, lon * 1.0, angle * 1.0}

  def build(_, _, _, nil), do: %{}

  def build(assets, requests, scene, rate) do
    keys =
      for %{
            model: Illumination,
            subject: %{latitude_deg: lat, longitude_deg: lon, altitude_km: h},
            parameters: %{"maximum_target_sun_elevation_deg" => angle}
          } <- requests,
          h == 0 and is_number(angle) and angle >= -90 and angle <= 90,
          uniq: true,
          do: key(lat, lon, angle)

    if keys == [] do
      %{}
    else
      first = Enum.min(for a <- assets, do: hd(a.trajectory.states).epoch.seconds_since_j2000)

      last =
        Enum.max(for a <- assets, do: List.last(a.trajectory.states).epoch.seconds_since_j2000)

      width = max(300, ceil((last - first) / 288))

      slabs =
        for i <- 0..(max(1, ceil((last - first) / width)) - 1) do
          a = first + i * width
          b = min(last, a + width)
          {a, b, fixed_sun(scene, (a + b) / 2), rate * (b - a) / 2 + 1.0e-10}
        end

      Map.new(keys, fn {lat, lon, angle} = key ->
        phi = SphericalScene.radians(lat)
        lambda = SphericalScene.radians(lon)

        up =
          {:math.cos(phi) * :math.cos(lambda), :math.cos(phi) * :math.sin(lambda), :math.sin(phi)}

        threshold = :math.sin(SphericalScene.radians(angle))
        # The site normal is fixed in this frame. The unit Sun direction moves
        # by at most (inertial Sun rate + Earth rotation rate) * elapsed time.
        possible =
          Enum.reduce(slabs, [], fn {a, b, sun, drift}, acc ->
            if is_nil(sun) or Vector3.dot(up, sun) - drift <= threshold do
              case acc do
                [{start, ^a} | tail] -> [{start, b} | tail]
                _ -> [{a, b} | acc]
              end
            else
              acc
            end
          end)

        {key, Enum.reverse(possible)}
      end)
    end
  end

  defp fixed_sun(scene, t) do
    case scene.environment_provider.at(Epoch.new!(t, scene.time_scale), scene.environment_config) do
      {:ok, env} ->
        {x, y, z} =
          Orbital.Foundation.Arguments.unit!(env.sun_direction, "environment sun direction")

        c = :math.cos(env.rotation_angle_rad)
        s = :math.sin(env.rotation_angle_rad)
        {c * x + s * y, -s * x + c * y, z}

      _ ->
        nil
    end
  end

  def intersect(spans, nil), do: spans
  def intersect(spans, night), do: intersect(spans, night, [])
  defp intersect([], _, acc), do: Enum.reverse(acc)
  defp intersect(_, [], acc), do: Enum.reverse(acc)

  defp intersect([{a, b} | xs] = x, [{c, d} | ys] = y, acc) do
    left = max(a, c)
    right = min(b, d)
    acc = if left <= right, do: [{left, right} | acc], else: acc
    if b <= d, do: intersect(xs, y, acc), else: intersect(x, ys, acc)
  end
end
