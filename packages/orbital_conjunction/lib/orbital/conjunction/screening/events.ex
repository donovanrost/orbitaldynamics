defmodule Orbital.Conjunction.Screening.Events do
  @moduledoc false
  alias Orbital.Conjunction.Screening.Assessment
  alias Orbital.Artifact.Encoding

  def group(updates, tolerance, analysis) do
    {named, inferred} = Enum.split_with(updates, &is_binary(&1["reported"]["CONJUNCTION_ID"]))

    explicit =
      named
      |> Enum.group_by(&[&1["originator"], &1["reported"]["CONJUNCTION_ID"]])
      |> Enum.map(fn {key, rows} ->
        flags =
          if length(Enum.uniq_by(rows, &pair/1)) > 1,
            do: ["conjunction_id_pair_conflict"],
            else: []

        event(["explicit" | key], rows, flags, analysis)
      end)

    fallback =
      inferred
      |> Enum.group_by(&[&1["originator"], pair(&1)])
      |> Enum.flat_map(fn {key, rows} -> clusters(key, rows, tolerance, analysis) end)

    events = explicit ++ fallback
    mixed = mixed_ids(events, tolerance)

    events
    |> Enum.map(fn e ->
      if MapSet.member?(mixed, e["event_id"]) do
        %{
          e
          | "flags" => Enum.sort(["mixed_identity_overlap" | e["flags"]]),
            "review_required" => true
        }
      else
        e
      end
    end)
    |> Enum.sort_by(& &1["event_id"])
  end

  defp pair(row), do: row["objects"] |> Enum.map(& &1["identity"]) |> Enum.sort()

  defp clusters(key, rows, tol, analysis) do
    groups =
      rows
      |> Enum.sort_by(& &1["tca_tai_s"])
      |> Enum.reduce([], fn row, acc ->
        t = row["tca_tai_s"]

        case acc do
          [{anchor, _, old, ambiguous} | rest] when t - anchor <= tol ->
            [{anchor, t, [row | old], ambiguous} | rest]

          [{a, last, old, flag} | rest] ->
            near = t - last <= tol
            [{t, t, [row], near}, {a, last, old, flag or near} | rest]

          [] ->
            [{t, t, [row], false}]
        end
      end)

    for {anchor, _, updates, near} <- groups do
      event(
        ["fallback", key, anchor],
        updates,
        if(near, do: ["ambiguous_grouping"], else: []),
        analysis
      )
    end
  end

  # Sweep each source/pair twice. A long explicit window can overlap many fallback events.
  defp mixed_ids(events, tol) do
    windows =
      for e <- events, {pair, rows} <- Enum.group_by(e["updates"], &pair/1) do
        {lo, hi} = Enum.min_max_by(rows, & &1["tca_tai_s"])

        {[e["originator"], pair],
         {lo["tca_tai_s"], hi["tca_tai_s"], e["event_id"], e["identity_method"]}}
      end

    windows
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.reduce(MapSet.new(), fn {_, items}, acc ->
      {a, b} = Enum.split_with(Enum.sort(items), &(elem(&1, 3) == "explicit"))
      acc |> overlaps(a, b, tol) |> overlaps(b, a, tol)
    end)
  end

  defp overlaps(acc, targets, others, tol) do
    {_, _, ids} =
      targets
      |> Enum.sort_by(&elem(&1, 1))
      |> Enum.reduce({others, nil, acc}, fn {lo, hi, id, _}, {remaining, max_end, ids} ->
        {max_end, remaining} = consume(remaining, hi + tol, max_end)
        ids = if is_number(max_end) and max_end >= lo - tol, do: MapSet.put(ids, id), else: ids
        {remaining, max_end, ids}
      end)

    ids
  end

  defp consume([{lo, hi, _, _} | rest], bound, max_end) when lo <= bound,
    do: consume(rest, bound, if(is_nil(max_end), do: hi, else: max(hi, max_end)))

  defp consume(rest, _, max_end), do: {max_end, rest}

  defp event(key, rows, flags, analysis) do
    updates = Enum.sort_by(rows, &{&1["creation_tai_s"], &1["message_id"], &1["member"]})
    latest = List.last(updates)
    previous = Enum.at(updates, -2)
    {lo, hi} = Enum.min_max_by(rows, & &1["tca_tai_s"])

    Map.merge(summary(updates), %{
      "event_id" => Encoding.content_digest(key),
      "identity_method" => hd(key),
      "originator" => latest["originator"],
      "flags" => flags,
      "updates" => updates,
      "review_required" => flags != [] or Assessment.review?(latest),
      "tca_span_tai_s" => [lo["tca_tai_s"], hi["tca_tai_s"]],
      "tca_passed" => latest["tca_tai_s"] <= analysis,
      "change" => delta(previous, latest)
    })
  end

  def summary(updates) do
    latest = List.last(updates)

    peak =
      updates
      |> Enum.filter(&is_number(&1["selected_pc"]))
      |> Enum.max_by(& &1["selected_pc"], fn -> %{} end)

    %{
      "update_count" => length(updates),
      "first_member" => hd(updates)["member"],
      "latest_member" => latest["member"],
      "tier" => latest["tier"],
      "tier_floor" => latest["tier_floor"],
      "latest_quality" => latest["quality"],
      "latest_pc" => latest["selected_pc"],
      "max_pc" => peak["selected_pc"],
      "max_member" => peak["member"]
    }
  end

  defp delta(nil, _), do: nil

  defp delta(a, b) do
    x = a["selected_pc"]
    y = b["selected_pc"]

    %{
      "miss_m" => b["reported"]["MISS_DISTANCE"] - a["reported"]["MISS_DISTANCE"],
      "log10_pc" =>
        if(is_number(x) and x > 0 and is_number(y) and y > 0, do: :math.log10(y) - :math.log10(x))
    }
  end
end
