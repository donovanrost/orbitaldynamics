defmodule Orbital.MissionReference.ReferenceResolution.SiteRequests do
  @moduledoc false
  alias Orbital.MissionAnalysis.{Discovery, PairScreen, SampledScreen}
  alias Discovery.SiteIndex

  def selector(assets, requests, scene, known, context, coarse?) do
    ordered = Enum.with_index(requests)

    {indexed, fallback} =
      Enum.split_with(ordered, fn
        {%{
           model: model,
           subject: target,
           segment: nil
         }, _} ->
          PairScreen.module_for(%{model: model}) == SampledScreen and
            MapSet.member?(known, SiteIndex.key(target))

        _ ->
          false
      end)

    by_site =
      Enum.group_by(indexed, fn {r, _} -> SiteIndex.key(r.subject) end)

    by_model = Enum.group_by(indexed, fn {r, _} -> r.model end)
    by_start = Enum.sort_by(indexed, fn {r, _} -> r.starts_at_s end, :desc)
    by_end = Enum.sort_by(indexed, fn {r, _} -> r.ends_at_s end)
    valid = validated_payloads(assets, by_model, scene)

    # A homogeneous payload lets all assets share a bounded table of site
    # predicates. Heterogeneous payloads use the ordinary per-pair check.
    predicates =
      if coarse? do
        for {model, rows} <- by_model,
            adapter = Discovery.adapter(model),
            [payload] <- [Enum.uniq(Enum.map(assets, & &1.capabilities[model]))],
            MapSet.member?(valid, {model, payload}),
            {r, _} <- rows,
            into: %{} do
          {:ok, session, _} = model.prepare(r, payload, scene)
          {r.id, adapter.filter(session, context[model])}
        end
      end

    fn asset, lookup, plan? ->
      case lookup.(asset, :site_hits) do
        nil ->
          requests

        spans ->
          states = asset.trajectory.states
          first = Orbital.Foundation.Epoch.to_seconds(hd(states).epoch)
          last = Orbital.Foundation.Epoch.to_seconds(List.last(states).epoch)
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

          levels = if predicates, do: lookup.(asset, :coarse_levels)

          selected =
            for {site, intervals} <- spans,
                {r, _} = row <- Map.get(by_site, site, []),
                Enum.any?(intervals, fn {a, b} -> a <= r.ends_at_s and b >= r.starts_at_s end),
                proof = possible(levels, predicates, r, intervals, first, last, plan?),
                do: {row, proof}

          # Only homogeneous, validated payloads have a predicate.
          # Keep the complete filtered spans on this worker for charging and search.
          plans =
            for {{r, _}, spans} when is_list(spans) <- selected, into: %{} do
              {:ok, session, assumptions} =
                r.model.prepare(r, asset.capabilities[r.model], scene)

              {r.id, {session, assumptions, spans}}
            end

          selected = Enum.map(selected, &elem(&1, 0))

          candidates =
            (selected ++ missing ++ outside ++ fallback)
            |> Enum.uniq_by(&elem(&1, 1))
            |> Enum.sort_by(&elem(&1, 1))
            |> Enum.map(&elem(&1, 0))

          if plan?, do: {candidates, plans}, else: candidates
      end
    end
  end

  defp possible(nil, _, _, _, _, _, _), do: true

  defp possible(levels, predicates, request, spans, first, last, plan?) do
    case predicates[request.id] do
      nil ->
        true

      _ when request.starts_at_s < first or request.ends_at_s > last ->
        true

      filter when plan? ->
        case filter.(levels, spans) do
          [] -> false
          candidates -> candidates
        end

      filter ->
        filter.(levels, spans) != []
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
