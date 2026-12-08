defmodule Orbital.MissionReference.ReferenceResolution.SiteRequests do
  @moduledoc false
  alias Orbital.MissionReference.Models.Imaging
  alias Orbital.Reflector.Models.Illumination

  def selector(assets, requests, scene, known, hits) do
    ordered = Enum.with_index(requests)

    {indexed, fallback} =
      Enum.split_with(ordered, fn
        {%{
           model: model,
           subject: %{altitude_km: h, latitude_deg: lat, longitude_deg: lon},
           segment: nil
         }, _} ->
          model in [Imaging, Illumination] and h == 0 and MapSet.member?(known, {lat, lon})

        _ ->
          false
      end)

    by_site =
      Enum.group_by(indexed, fn {r, _} -> {r.subject.latitude_deg, r.subject.longitude_deg} end)

    by_model = Enum.group_by(indexed, fn {r, _} -> r.model end)
    by_start = Enum.sort_by(indexed, fn {r, _} -> r.starts_at_s end, :desc)
    by_end = Enum.sort_by(indexed, fn {r, _} -> r.ends_at_s end)
    valid = validated_payloads(assets, by_model, scene)

    fn asset ->
      case hits.(asset) do
        nil ->
          requests

        spans ->
          states = asset.trajectory.states
          first = hd(states).epoch.seconds_since_j2000
          last = List.last(states).epoch.seconds_since_j2000
          # Preserve unsupported/invalid payload and no-coverage explanations.
          # All spacecraft share the site and time indexes, even with distinct payloads.
          missing =
            for {model, rows} <- by_model,
                not MapSet.member?(valid, {model, asset.capabilities[model]}),
                row <- rows,
                do: row

          outside =
            Enum.take_while(by_start, fn {r, _} -> r.starts_at_s >= last end) ++
              Enum.take_while(by_end, fn {r, _} -> r.ends_at_s <= first end)

          selected =
            for {site, intervals} <- spans,
                {r, _} = row <- Map.get(by_site, site, []),
                Enum.any?(intervals, fn {a, b} -> a <= r.ends_at_s and b >= r.starts_at_s end),
                do: row

          (selected ++ missing ++ outside ++ fallback)
          |> Enum.uniq_by(&elem(&1, 1))
          |> Enum.sort_by(&elem(&1, 1))
          |> Enum.map(&elem(&1, 0))
      end
    end
  end

  # Validate once per distinct payload. Geometric exclusion cannot hide a
  # preparation error. Keep just the validated payload keys after this pass.
  defp validated_payloads(assets, by_model, scene) do
    assets
    |> Enum.flat_map(&Map.to_list(&1.capabilities))
    |> Enum.uniq()
    |> Enum.filter(fn {model, payload} ->
      Map.has_key?(by_model, model) and
        Enum.all?(by_model[model], fn {r, _} ->
          match?({:ok, _, _}, model.prepare(r, payload, scene))
        end)
    end)
    |> MapSet.new()
  end
end
