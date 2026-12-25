defmodule Orbital.Foundation.SurfaceSite do
  @moduledoc """
  A fixed site on the central-body surface: a ground station or an observation target.

  Latitude and longitude are geodetic degrees. Altitude is the ellipsoidal
  height in kilometers above the central body’s reference surface, and `minimum_elevation_deg` is the
  required spacecraft elevation above the site local horizon. `priority` is the
  non-negative planning weight of the site (default `1.0`); stations ignore it.

  For Earth observer timing coordinates, see `Orbital.Foundation.TimeScale.tdb_observer/2`.
  """

  @enforce_keys [
    :id,
    :latitude_deg,
    :longitude_deg,
    :altitude_km,
    :minimum_elevation_deg,
    :priority
  ]
  defstruct [:id, :latitude_deg, :longitude_deg, :altitude_km, :minimum_elevation_deg, :priority]

  @type t :: %__MODULE__{
          id: atom() | String.t(),
          latitude_deg: float(),
          longitude_deg: float(),
          altitude_km: float(),
          minimum_elevation_deg: float(),
          priority: float()
        }

  @doc """
  Creates a surface site.

  Options: `:altitude_km` (default `0.0`), `:minimum_elevation_deg` (default
  `0.0`) and `:priority` (default `1.0`).
  """
  @spec new!(atom() | String.t(), number(), number(), keyword()) :: t()
  def new!(id, latitude_deg, longitude_deg, opts \\ []) do
    altitude_km = Keyword.get(opts, :altitude_km, 0.0)
    minimum_elevation_deg = Keyword.get(opts, :minimum_elevation_deg, 0.0)
    priority = Keyword.get(opts, :priority, 1.0)

    cond do
      id in [nil, ""] ->
        raise ArgumentError, "surface site id is required"

      not number?(latitude_deg) or latitude_deg < -90.0 or latitude_deg > 90.0 ->
        raise ArgumentError, "latitude_deg must be between -90 and 90"

      not number?(longitude_deg) or longitude_deg < -180.0 or longitude_deg > 180.0 ->
        raise ArgumentError, "longitude_deg must be between -180 and 180"

      not number?(altitude_km) ->
        raise ArgumentError, "altitude_km must be numeric"

      not number?(minimum_elevation_deg) or minimum_elevation_deg < -90.0 or
          minimum_elevation_deg > 90.0 ->
        raise ArgumentError, "minimum_elevation_deg must be between -90 and 90"

      not number?(priority) or priority < 0.0 ->
        raise ArgumentError, "priority must be a non-negative number"

      true ->
        %__MODULE__{
          id: id,
          latitude_deg: latitude_deg * 1.0,
          longitude_deg: longitude_deg * 1.0,
          altitude_km: altitude_km * 1.0,
          minimum_elevation_deg: minimum_elevation_deg * 1.0,
          priority: priority * 1.0
        }
    end
  end

  defp number?(value), do: is_integer(value) or is_float(value)
end
