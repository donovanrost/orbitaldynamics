defmodule Orbital.Attitude.PassGeometry do
  @moduledoc "Pass samplers with a radial LVLH or station-tracking spacecraft."
  alias Orbital.Astro.{EarthOrientation.Matrix, PassGeometry}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Attitude.Alignment

  def sampler(site, at, attitude, ground, mounts \\ %{}),
    do: PassGeometry.sampler(site, at, bind(attitude), ground, mounts)

  def oriented_sampler(site, at, timeline, attitude, ground, mounts \\ %{}),
    do: PassGeometry.oriented_sampler(site, at, timeline, bind(attitude), ground, mounts)

  defp bind(fun) when is_function(fun, 1), do: fun

  defp bind(mode) when mode in [:nadir_fixed, :station_tracking] do
    fn state, transform, los, _t ->
      r = state.position_km
      v = state.velocity_km_s

      {z, x} =
        case mode do
          :nadir_fixed ->
            {Matrix.rotate(transform.matrix, V.scale(r, -1)), Matrix.rotate(transform.matrix, v)}

          :station_tracking ->
            {los, Matrix.rotate(transform.matrix, V.cross(r, v))}
        end

      case Alignment.from_direction(z, x) do
        {:ok, q} -> q
        {:unknown, _} -> raise ArgumentError, "tracking roll reference singular"
      end
    end
  end
end
