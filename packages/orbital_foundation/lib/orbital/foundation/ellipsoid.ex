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
  the rotation axis. Choose the nearest foot, preferring positive latitude on ties.
  The center has no unique surface normal.
  """
  def from_cartesian(_, {x, y, z}) when x == 0 and y == 0 and z == 0,
    do: raise(ArgumentError, "undefined geodetic coordinates at the center")

  def from_cartesian(%__MODULE__{a_km: a, f: f}, {x, y, z}) when x == 0 and y == 0,
    do: {if(z > 0, do: 90.0, else: -90.0), 0.0, abs(z) - a * (1 - f)}

  def from_cartesian(%__MODULE__{a_km: a, f: f}, {x, y, z}) do
    p2 = x * x + y * y
    p = :math.sqrt(p2)
    axis_ratio = 1.0 - f
    e2 = f * (2.0 - f)
    ae2 = a * e2
    # For f <= 0.00336 and r >= 0.90 a two Newton steps from k*z suffice.
    # Grid latitude errors were <= 2.3e-16 rad on this path.
    # Deep interiors and flatter shapes need a converged normal instead.
    if f <= 0.00336 and p2 + z * z >= 0.81 * a * a do
      b = axis_ratio * z
      u = step(p2, b, ae2, b)
      y2 = step(p2, b, ae2, u) / axis_ratio
      finish(x, y, z, p, y2, a, e2)
    else
      y2 = normal_z(p, z, axis_ratio, ae2)
      finish(x, y, z, p, y2, a, e2)
    end
  end

  @compile {:inline, finish: 7}
  defp finish(x, y, z, p, y2, a, e2) do
    normal_length = :math.sqrt(p * p + y2 * y2)
    sp = y2 / normal_length
    cp = p / normal_length
    height = p * cp + z * sp - a * :math.sqrt(1 - e2 * sp * sp)
    {:math.atan2(y2, p) / @rad, :math.atan2(y, x) / @rad, height}
  end

  @compile {:inline, step: 4}
  defp step(p2, b, d, u) do
    l2 = p2 + u * u
    l = :math.sqrt(l2)
    v = d / (l * l2)
    (b + v * u * u * u) / (1.0 - v * p2)
  end

  # For reduced latitude beta solve u = k |z| + ae² sin(beta),
  # u = p tan(beta). The residual is convex for u >= 0. Newton from
  # the upper bound converges down to the largest root (nearest foot).
  defp normal_z(_, z, _, d) when d == 0, do: z

  defp normal_z(p, z, k, ae2) when z == 0 do
    if p >= ae2, do: 0.0, else: :math.sqrt((ae2 - p) * (ae2 + p)) / k
  end

  defp normal_z(p, z, k, ae2) do
    b = k * abs(z)
    u = refine(p * p, b, ae2, b + ae2, 64)
    if z < 0, do: -u / k, else: u / k
  end

  defp refine(p2, b, d, u, left) do
    next = step(p2, b, d, u)
    if next >= u or left == 0, do: u, else: refine(p2, b, d, next, left - 1)
  end
end
