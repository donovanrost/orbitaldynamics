defmodule Orbital.MissionReference.ReferenceResolution.SiteIndex do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Vector3

  # Earth-fixed unit vectors have no discontinuity at the poles or antimeridian.
  # Each split bounds the corresponding coordinate in its two subtrees.
  def new(requests) do
    for %{subject: %{altitude_km: h, latitude_deg: lat, longitude_deg: lon}} <- requests,
        h == 0,
        uniq: true do
      phi = SphericalScene.radians(lat)
      lambda = SphericalScene.radians(lon)

      {{lat, lon},
       {:math.cos(phi) * :math.cos(lambda), :math.cos(phi) * :math.sin(lambda), :math.sin(phi)}}
    end
    |> tree(0)
  end

  defp tree(sites, axis) when length(sites) > 4 do
    sorted = Enum.sort_by(sites, fn {_, up} -> elem(up, axis) end)
    {left, [{_, pivot} | _] = right} = Enum.split(sorted, div(length(sorted), 2))
    next = rem(axis + 1, 3)
    {axis, elem(pivot, axis), tree(left, next), tree(right, next)}
  end

  defp tree(sites, _), do: sites

  def intervals([], _, _), do: %{}

  def intervals(tree, blocks, radius) do
    # Unknown enclosures cannot prove any site invisible for this trajectory.
    if Enum.any?(blocks, fn {_, _, center, _} -> center == :unknown end) do
      %{}
    else
      Enum.reduce(blocks, %{}, fn {a, b, center, reach}, acc ->
        norm = Vector3.norm(center)
        unit = Vector3.scale(center, 1 / norm)
        # dot(center, up) + reach >= radius gives this upper bound on
        # ||unit - up||. Round the broad phase outwards before tree traversal.
        horizon = radius - 1.0e-8
        chord = :math.sqrt(max(0.0, 2 * (1 - (horizon - reach) / norm))) + 1.0e-9

        query(
          tree,
          unit,
          chord,
          fn {key, up}, rows ->
            if visible?(center, up, reach, horizon) do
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
