defmodule Orbital.Foundation.Ellipsoid do
  @moduledoc """
  Reference ellipsoid for geodetic latitude, east longitude (degrees) and
  ellipsoidal height (kilometers). Its axes are fixed in terrestrial coordinates.
  """

  @enforce_keys [:name, :a_km, :f]
  defstruct @enforce_keys
  @type t :: %__MODULE__{name: atom(), a_km: float(), f: float()}
  @rad :math.pi() / 180

  def wgs84, do: %__MODULE__{name: :wgs84, a_km: 6378.137, f: 1 / 298.257223563}
  def sphere(radius), do: new!(:sphere, radius, 0)

  def new!(name, a, f)
      when is_atom(name) and is_number(a) and a > 0 and is_number(f) and f >= 0 and f < 1,
      do: %__MODULE__{name: name, a_km: a * 1.0, f: f * 1.0}

  def new!(_, _, _),
    do: raise(ArgumentError, "expected a named ellipsoid with a > 0 and 0 <= f < 1")

  def valid?(%__MODULE__{name: name, a_km: a, f: f} = shape),
    do:
      map_size(shape) == 4 and is_atom(name) and is_number(a) and a > 0 and is_number(f) and
        f >= 0 and f < 1

  def valid?(_), do: false

  def describe(%__MODULE__{} = shape),
    do: %{"name" => Atom.to_string(shape.name), "a_km" => shape.a_km, "f" => shape.f}

  def normal(latitude, longitude) do
    phi = latitude * @rad
    lon = longitude * @rad
    cp = :math.cos(phi)
    {cp * :math.cos(lon), cp * :math.sin(lon), :math.sin(phi)}
  end

  def site(ellipsoid, lat, lon, height) do
    up = normal(lat, lon)
    {up, origin(ellipsoid, up, height)}
  end

  def to_cartesian(ellipsoid, lat, lon, height),
    do: elem(site(ellipsoid, lat, lon, height), 1)

  @doc "Terrestrial position for a unit geodetic normal and ellipsoidal height."
  def origin(%__MODULE__{a_km: a, f: f}, {x, y, z}, h) do
    e2 = f * (2 - f)
    n = a / :math.sqrt(1 - e2 * z * z)
    {(n + h) * x, (n + h) * y, (n * (1 - e2) + h) * z}
  end

  @doc """
  Returns {latitude_deg, longitude_deg, height_km}. Longitude is zero on
  the rotation axis. The center has no unique surface normal.
  """
  def from_cartesian(_, {x, y, z}) when x == 0 and y == 0 and z == 0,
    do: raise(ArgumentError, "undefined geodetic coordinates at the center")

  def from_cartesian(%__MODULE__{a_km: a, f: f}, {x, y, z}) when x == 0 and y == 0,
    do: {if(z > 0, do: 90.0, else: -90.0), 0.0, abs(z) - a * (1 - f)}

  def from_cartesian(%__MODULE__{a_km: a, f: f}, {x, y, z}) do
    p = :math.sqrt(x * x + y * y)
    axis_ratio = 1 - f
    e2 = f * (2 - f)

    # Bowring's reduced latitude and both subsequent corrections need only
    # direction components. Defer atan2 until the final direction is known.
    reduced_x = axis_ratio * p
    length = :math.sqrt(reduced_x * reduced_x + z * z)
    sb = z / length
    cb = reduced_x / length
    y0 = z + e2 * a / axis_ratio * sb * sb * sb
    x0 = p - e2 * a * cb * cb * cb
    y1 = corrected_z(x0, y0, z, a * e2, axis_ratio)
    y2 = corrected_z(p, y1, z, a * e2, axis_ratio)
    normal_length = :math.sqrt(p * p + y2 * y2)
    sp = y2 / normal_length
    cp = p / normal_length
    height = p * cp + z * sp - a * :math.sqrt(1 - e2 * sp * sp)
    {:math.atan2(y2, p) / @rad, :math.atan2(y, x) / @rad, height}
  end

  defp corrected_z(x, y, z, ae2, axis_ratio) do
    reduced_y = axis_ratio * y
    z + ae2 * y / :math.sqrt(x * x + reduced_y * reduced_y)
  end
end
