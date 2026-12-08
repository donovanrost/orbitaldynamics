defmodule Orbital.MissionReference.ReferenceResolution.SiteRequests do
  @moduledoc false
  alias Orbital.MissionReference.Models.Imaging
  alias Orbital.Reflector.Models.Illumination

  # Validate once per distinct payload configuration. Excluding a pair early
  # must not hide an invalid payload/request that ordinary preparation rejects.
  def selector(assets, requests, scene, known, hits) do
    ordered = Enum.with_index(requests)

    groups =
      assets
      |> Enum.map(&group/1)
      |> Enum.uniq()
      |> Map.new(fn
        {caps, start, stop} = key ->
          {sites, fallback} =
            Enum.reduce(ordered, {%{}, []}, fn {r, _} = row, {sites, other} ->
              with true <- r.model in [Imaging, Illumination] and is_nil(r.segment),
                   %{altitude_km: altitude, latitude_deg: lat, longitude_deg: lon}
                   when altitude == 0 <- r.subject,
                   true <- r.starts_at_s < stop and r.ends_at_s > start,
                   true <- MapSet.member?(known, {lat, lon}),
                   {:ok, payload} <- Map.fetch(caps, r.model),
                   {:ok, _, _} <- r.model.prepare(r, payload, scene) do
                {Map.update(sites, {lat, lon}, [row], &[row | &1]), other}
              else
                _ -> {sites, [row | other]}
              end
            end)

          {key, {sites, fallback}}
      end)

    fn asset ->
      case hits.(asset) do
        nil ->
          requests

        spans ->
          {sites, fallback} = Map.fetch!(groups, group(asset))

          Enum.reduce(spans, fallback, fn {site, intervals}, acc ->
            Enum.reduce(Map.get(sites, site, []), acc, fn {r, _} = row, acc ->
              if Enum.any?(intervals, fn {a, b} -> a <= r.ends_at_s and b >= r.starts_at_s end),
                do: [row | acc],
                else: acc
            end)
          end)
          |> Enum.sort_by(&elem(&1, 1))
          |> Enum.map(&elem(&1, 0))
      end
    end
  end

  defp group(asset) do
    states = asset.trajectory.states

    {asset.capabilities, hd(states).epoch.seconds_since_j2000,
     List.last(states).epoch.seconds_since_j2000}
  end
end
