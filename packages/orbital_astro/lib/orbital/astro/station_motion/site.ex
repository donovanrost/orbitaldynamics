defmodule Orbital.Astro.StationMotion.Site do
  @moduledoc """
  Tide-free reference coordinates in ITRF kilometres. Pair `:velocity_m_year`
  with `:reference_epoch` for linear plate motion. Supply one parsed `:blq`
  block for ocean loading. All observation axes use the reference ellipsoid.
  """
  alias Orbital.Astro.StationMotion.BLQ
  alias Orbital.Foundation.{Epoch, Ellipsoid, SurfaceSite, Vector3}
  @enforce_keys [:id, :position_km, :surface]
  defstruct @enforce_keys ++ [:velocity_m_year, :reference_epoch, :blq]

  def new!(id, position, opts \\ []) do
    opts =
      Keyword.validate!(opts, [:minimum_elevation_deg, :velocity_m_year, :reference_epoch, :blq])

    v = opts[:velocity_m_year]
    t = opts[:reference_epoch]

    unless Vector3.valid?(position) and Vector3.norm(position) > 0 and
             ((is_nil(v) and is_nil(t)) or (Vector3.valid?(v) and is_struct(t, Epoch))) and
             (is_nil(opts[:blq]) or is_struct(opts[:blq], BLQ)),
           do: raise(ArgumentError, "invalid station coordinates, velocity/epoch pair or BLQ")

    {lat, lon, h} = Ellipsoid.from_cartesian(Ellipsoid.wgs84(), position)

    surface =
      SurfaceSite.new!(id, lat, lon,
        altitude_km: h,
        minimum_elevation_deg: Keyword.get(opts, :minimum_elevation_deg, 0)
      )

    %__MODULE__{
      id: id,
      position_km: position,
      surface: surface,
      velocity_m_year: v,
      reference_epoch: t,
      blq: opts[:blq]
    }
  end

  def describe(site) do
    blq =
      if b = site.blq do
        hash = :crypto.hash(:sha256, :erlang.term_to_binary(b.rows, [:deterministic]))
        %{name: b.name, cmc: b.cmc, sha256: Base.encode16(hash, case: :lower)}
      end

    site
    |> Map.take([:id, :position_km, :velocity_m_year, :reference_epoch])
    |> Map.put(:blq, blq)
  end
end
