defmodule Orbital.Astro.ReferenceData.Checks do
  @moduledoc "Earth orientation checks shared by studies and independent comparisons."
  alias Orbital.Artifact.Dataset
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Astro.ReferenceData.Finding

  def orientation(%Series{} = s, spans, policy) do
    config = policy["earth_orientation"]
    ref = Dataset.ref(s.dataset)

    with {:ok, errors} <- formal_errors(s, ref, spans, config["formal_error"] || %{}),
         {:ok, groups} <- Series.prediction_support(s, spans),
         {:ok, age} <- snapshot_age(s, ref, config["snapshot_age"], policy["as_of"]) do
      counts = Map.new(groups, fn {k, v} -> {k, v.count} end)
      leads = Map.new(groups, fn {k, v} -> {k, v.max_lead_days} end)
      predicted = Enum.any?(counts, fn {_, n} -> n > 0 end)

      {:ok,
       [
         %Finding{
           kind: :earth_orientation,
           ref: ref,
           check: :coverage,
           measurement: s.provenance.coverage_mjd,
           outcome: :pass
         },
         %Finding{
           kind: :earth_orientation,
           ref: ref,
           check: :predicted,
           measurement: counts,
           outcome: if(predicted, do: Finding.action(config["predicted"]), else: :pass)
         },
         limited(
           :earth_orientation,
           ref,
           :prediction_lead,
           leads,
           Enum.max(Map.values(leads)),
           config["prediction_lead"]
         )
       ] ++ age ++ errors}
    end
  end

  def orientation(_, _, policy) do
    if map_size(policy["earth_orientation"]["formal_error"] || %{}) > 0,
      do: {:error, :formal_error_requires_series},
      else: {:ok, []}
  end

  defp formal_errors(s, ref, spans, limits) do
    with {:ok, bounds} <- Series.uncertainty(s, spans) do
      case Map.keys(limits) -- Map.keys(bounds) do
        [] ->
          findings =
            for {name, bound} <- Enum.sort(bounds) do
              limit = limits[name]

              outcome =
                if limit && (bound.unavailable != [] or bound.max > limit["max"]),
                  do: Finding.action(limit["on_exceed"]),
                  else: :pass

              %Finding{
                kind: :earth_orientation,
                ref: ref,
                check: :formal_error,
                measurement: Map.put(bound, :quantity, name),
                limit: limit,
                outcome: outcome
              }
            end

          {:ok, findings}

        keys ->
          {:error, {:incompatible_formal_error, Enum.sort(keys)}}
      end
    end
  end

  defp snapshot_age(_, _, nil, _), do: {:ok, []}

  defp snapshot_age(%{provenance: %{retrieved_on: %Date{} = retrieved}}, ref, limit, as_of) do
    days = Date.diff(Date.from_iso8601!(as_of), retrieved)

    if days < 0,
      do: {:error, :snapshot_from_future},
      else: {:ok, [limited(:earth_orientation, ref, :snapshot_age, days, days, limit)]}
  end

  defp snapshot_age(_, _, _, _), do: {:error, :missing_snapshot_retrieval_date}

  defp limited(kind, ref, check, measurement, value, limit) do
    outcome =
      Finding.limit_outcome(value, limit)

    %Finding{
      kind: kind,
      ref: ref,
      check: check,
      measurement: measurement,
      limit: limit,
      outcome: outcome
    }
  end
end
