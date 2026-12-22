defmodule Orbital.MissionReference.ReferenceResolution.SiteIndex do
  @moduledoc false
  alias Orbital.Foundation.{CentralBody, Ellipsoid}
  alias Orbital.Foundation.Vector3

  def key(%{latitude_deg: lat, longitude_deg: lon, altitude_km: h})
      when is_number(lat) and is_number(lon) and is_number(h),
      do: {lat + 0.0, lon + 0.0, h + 0.0}

  def key(_), do: nil

  def keys(requests) do
    for %{subject: target} <- requests, site = key(target), into: MapSet.new(), do: site
  end

  # Earth-fixed unit vectors have no discontinuity at the poles or antimeridian.
  # Each split bounds the corresponding coordinate in its two subtrees.
  def new(requests, body \\ CentralBody.earth()) do
    from_keys(keys(requests), body)
  end

  def from_keys(keys, body) do
    shape = CentralBody.surface(body)

    sites =
      for {lat, lon, h} = key <- keys do
        {up, origin} = Ellipsoid.site(shape, lat, lon, h)
        offset = Vector3.dot(up, origin)
        {key, up, offset}
      end

    {tree(sites, 0), Enum.min(Enum.map(sites, &elem(&1, 2)), fn -> 0.0 end)}
  end

  defp tree(sites, axis) when length(sites) > 4 do
    sorted = Enum.sort_by(sites, fn {_, up, _} -> elem(up, axis) end)
    {left, [{_, pivot, _} | _] = right} = Enum.split(sorted, div(length(sorted), 2))
    next = rem(axis + 1, 3)
    {axis, elem(pivot, axis), tree(left, next), tree(right, next)}
  end

  defp tree(sites, _), do: sites

  def intervals({[], _}, _), do: %{}

  def intervals({tree, minimum_offset}, blocks) do
    # Unknown enclosures cannot prove any site invisible for this trajectory.
    if Enum.any?(blocks, fn {_, _, center, _} -> center == :unknown end) do
      %{}
    else
      Enum.reduce(blocks, %{}, fn {a, b, center, reach}, acc ->
        norm = Vector3.norm(center)
        unit = Vector3.scale(center, 1 / norm)
        # dot(center, up) + reach >= minimum_offset gives this upper bound on
        # ||unit - up||. Round the broad phase outwards before tree traversal.
        horizon = minimum_offset - 1.0e-8
        chord = :math.sqrt(max(0.0, 2 * (1 - (horizon - reach) / norm))) + 1.0e-9

        query(
          tree,
          unit,
          chord,
          fn {key, up, offset}, rows ->
            if visible?(center, up, reach, offset - 1.0e-8) do
              Map.update(rows, key, [{a, b}], fn
                [{first, ^a} | rest] -> [{first, b} | rest]
                intervals -> [{a, b} | intervals]
              end)
            else
              rows
            end
          end,
          acc
        )
      end)
      |> Map.new(fn {key, reversed} -> {key, Enum.reverse(reversed)} end)
    end
  end

  defp visible?(center, up, reach, horizon), do: Vector3.dot(center, up) + reach >= horizon

  defp query(sites, _, _, visit, acc) when is_list(sites), do: Enum.reduce(sites, acc, visit)

  defp query({axis, split, left, right}, unit, chord, visit, acc) do
    mid = elem(unit, axis)
    acc = if mid - chord <= split, do: query(left, unit, chord, visit, acc), else: acc
    if mid + chord >= split, do: query(right, unit, chord, visit, acc), else: acc
  end
end
