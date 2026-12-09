defmodule Orbital.Astro.Topocentric do
  @moduledoc """
  Station-centred east-north-up and south-east-zenith coordinates, fixed in ITRF.
  Supply terrestrial target position (km) and coordinate velocity (km/s).
  Look angles are geometric; azimuth increases clockwise from north.
  """
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.{SurfaceSite, CentralBody, Vector3}
  @rad :math.pi() / 180
  @epsilon 2.220446049250313e-16
  @enforce_keys [:origin, :basis]
  defstruct @enforce_keys

  @doc "Build a spherical site from its geocentric latitude and longitude."
  def prepare(%SurfaceSite{} = site, %CentralBody{} = body) do
    basis = basis(site.latitude_deg, site.longitude_deg)

    %__MODULE__{
      basis: basis,
      origin: Vector3.scale(elem(basis, 2), body.equatorial_radius_km + site.altitude_km)
    }
  end

  @doc "Build from an ITRF station position and the latitude and longitude of its surface normal in degrees."
  def prepare(origin, lat, lon) do
    unless Vector3.valid?(origin) and is_number(lat) and lat >= -90 and lat <= 90 and
             is_number(lon) and lon >= -180 and lon <= 180 do
      raise ArgumentError,
            "expected an ITRF position in km, latitude in [-90, 90] and longitude in [-180, 180] degrees"
    end

    %__MODULE__{origin: origin, basis: basis(lat, lon)}
  end

  defp basis(lat, lon) do
    lon = lon * :math.pi() / 180.0
    lat = lat * :math.pi() / 180.0
    sl = :math.sin(lon)
    cl = :math.cos(lon)
    sp = :math.sin(lat)
    cp = :math.cos(lat)
    {{-sl, cl, 0}, {-sp * cl, -sp * sl, cp}, {cp * cl, cp * sl, sp}}
  end

  def enu(site, position), do: Matrix.rotate(site.basis, Vector3.subtract(position, site.origin))

  def sez(site, position) do
    {east, north, up} = enu(site, position)
    {-north, east, up}
  end

  @doc """
  Return geometric range, azimuth, elevation and their rates. At zenith or nadir
  azimuth and both angular rates are undefined. Four machine epsilons times the
  largest position length allow for rounding in the origin subtraction and
  three-term projections onto the horizontal axes.
  """
  def look_angles(site, position, velocity) do
    {e, n, u} = ray = enu(site, position)
    {de, dn, du} = delta = Matrix.rotate(site.basis, velocity)
    range = Vector3.norm(ray)

    if range == 0 do
      {:error, :coincident_site}
    else
      h = :math.sqrt(e * e + n * n)
      tol = 4 * @epsilon * max(range, Vector3.norm(site.origin))

      {az, az_rate, el_rate} =
        if h <= tol do
          {nil, nil, nil}
        else
          angle = :math.atan2(e, n) / @rad
          az = if angle < 0, do: angle + 360, else: angle

          {if(az == 360, do: 0.0, else: az), (n * de - e * dn) / (h * h * @rad),
           (h * du - u * (e * de + n * dn) / h) / (range * range * @rad)}
        end

      {:ok,
       %{
         range_km: range,
         range_rate_km_s: Vector3.dot(ray, delta) / range,
         azimuth_deg: az,
         elevation_deg: :math.atan2(u, h) / @rad,
         azimuth_rate_deg_s: az_rate,
         elevation_rate_deg_s: el_rate
       }}
    end
  end

  @doc false
  def fixed_elevation({x, y, z}, {{ux, uy, uz}, {gx, gy, gz}}) do
    # Scalar access scans only need the vertical projection and distance.
    dx = x - gx
    dy = y - gy
    dz = z - gz
    distance = :math.sqrt(dx * dx + dy * dy + dz * dz)

    if distance == 0 do
      90.0
    else
      vertical = dx * ux + dy * uy + dz * uz
      :math.asin(clamp_unit(vertical / distance)) * 180.0 / :math.pi()
    end
  end

  defp clamp_unit(value) when value < -1.0, do: -1.0
  defp clamp_unit(value) when value > 1.0, do: 1.0
  defp clamp_unit(value), do: value
end
