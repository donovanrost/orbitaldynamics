defmodule Orbital.Astro.PassGeometry do
  @moduledoc """
  Downlink geometry in terrestrial axes. Use a shared orientation timeline with
  inertial spacecraft states, or supply a prepared transform alongside each state.
  Spacecraft tracking points body +Z at the station and +X toward the projected
  orbital normal. Ground tracking points +Z at the spacecraft and aligns +X
  horizontally with increasing azimuth (east at north). At the zenith keyhole
  +X is station east. Mount quaternions map parent coordinates into antenna coordinates.
  """
  alias Orbital.Astro.{FrameTransform, LocalOrbitalFrame, Topocentric}
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Frame, Quaternion, Vector3}
  @axes {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}

  @doc """
  Sample inertial states using the same Earth-orientation timeline as access detection.
  Each state supplies its own frame and epoch. A rejected transform raises ArgumentError.
  """
  def oriented_sampler(site, state_at, %Timeline{} = timeline, attitude, ground, mounts \\ %{}) do
    oriented = fn t ->
      state = state_at.(t)

      case FrameTransform.prepare(state.frame, Frame.itrf(), state.epoch, timeline) do
        {:ok, transform} -> {state, transform}
        {:error, reason} -> raise ArgumentError, "pass orientation failed: #{inspect(reason)}"
      end
    end

    sampler(site, oriented, attitude, ground, mounts)
  end

  def sampler(%Topocentric{} = site, state_at, attitude, ground, mounts \\ %{}) do
    tx_mount = mount_axes(Map.get(mounts, :spacecraft, {1, 0, 0, 0}))
    rx_mount = mount_axes(Map.get(mounts, :ground, {1, 0, 0, 0}))

    fn t ->
      {state, transform} = state_at.(t)
      position = Prepared.position(transform, state.position_km)
      delta = Vector3.subtract(position, site.origin)
      range = Vector3.norm(delta)
      if range <= 0, do: raise(ArgumentError, "coincident site")
      up_ray = Vector3.scale(delta, 1 / range)
      los = Vector3.scale(up_ray, -1)
      {east, north, up} = Matrix.rotate(site.basis, up_ray)
      horizontal = :math.sqrt(east * east + north * north)
      body = body_axes(attitude, state, transform, los, t)

      ground_axes =
        case ground do
          :enu_fixed ->
            site.basis

          :tracking ->
            x =
              if horizontal <= 1.0e-12,
                do: elem(site.basis, 0),
                else: Vector3.scale(Vector3.cross(up_ray, elem(site.basis, 2)), 1 / horizontal)

            {x, Vector3.cross(up_ray, x), up_ray}
        end

      %{
        range_km: range,
        elevation_deg: :math.atan2(up, horizontal) * 180 / :math.pi(),
        los: los,
        spacecraft_axes: Matrix.multiply(tx_mount, body),
        ground_axes: Matrix.multiply(rx_mount, ground_axes)
      }
    end
  end

  defp body_axes(:nadir_fixed, state, transform, _los, _t) do
    {:ok, frame} = LocalOrbitalFrame.prepare(state, :lvlh, :inertial)
    Matrix.multiply(frame.matrix, Matrix.transpose(transform.matrix))
  end

  defp body_axes(:station_tracking, state, transform, los, _t) do
    normal =
      Vector3.cross(state.position_km, state.velocity_km_s)
      |> then(&Matrix.rotate(transform.matrix, &1))

    case Quaternion.from_direction(los, normal) do
      {:ok, q} -> axes(q)
      {:unknown, _} -> raise ArgumentError, "tracking roll reference singular"
    end
  end

  defp body_axes(fun, _state, transform, _los, t) when is_function(fun, 1),
    do: Matrix.multiply(axes(fun.(t)), Matrix.transpose(transform.matrix))

  defp mount_axes(q), do: q |> Quaternion.new!() |> Quaternion.inverse() |> axes()

  defp axes(q) do
    {x, y, z} = @axes
    {Quaternion.rotate(q, x), Quaternion.rotate(q, y), Quaternion.rotate(q, z)}
  end
end
