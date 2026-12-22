defmodule Orbital.Astro.SurfaceCap do
  @moduledoc """
  Geodetic surface centres and conservative bounds on an oblate ellipsoid.

  Scaling the fixed z coordinate by a/b maps the ellipsoid onto a sphere
  of radius a. Lines and tangent planes map to lines and tangent planes,
  preserving visibility. Angles on this sphere use reduced latitude.
  """
  alias Orbital.Foundation.{Ellipsoid, Vector3}

  @doc "Prepare ellipsoid axes in kilometres and the fixed z scale a/b."
  def new(%Ellipsoid{a_km: a, f: f} = shape) do
    %{shape: shape, a: a, b: a * (1 - f), k: 1 / (1 - f)}
  end

  @doc "Map a body-fixed vector to the auxiliary sphere, preserving its units."
  def scaled(%{k: k}, {x, y, z}), do: {x, y, k * z}

  @doc "Geodetic latitude and east longitude in degrees to fixed and scaled positions in km."
  def center(surface, lat, lon) do
    point = Ellipsoid.to_cartesian(surface.shape, lat, lon, 0)
    %{point: point, axis: scaled(surface, point)}
  end

  @doc """
  Enclose a geodesic disk of radius s km. A chord is no longer than its
  surface path. Scaling stretches that path by at most a/b, so its endpoints
  on the a-sphere are separated by at most (a/b)s/a radians.
  """
  def disk(surface, lat, lon, s) do
    Map.merge(center(surface, lat, lon), %{
      ball: min(s, 2 * surface.a),
      angle: min(:math.pi(), s / surface.b)
    })
  end

  def separation(u, v), do: :math.atan2(Vector3.norm(Vector3.cross(u, v)), Vector3.dot(u, v))

  # The derivative of normalize(Tv) projects T onto the tangent plane and
  # divides by |Tv| >= 1 for unit v. Integrate along any arc, including
  # arbitrary-axis attitude drift or a radius of the apparent solar disk.
  def spread(surface, radians), do: surface.k * radians
end
