defmodule Orbital.Conjunction.Screening.Events do
  @moduledoc false
  alias Orbital.Conjunction.Screening.{Assessment, Sort}
  alias Orbital.Artifact.Encoding

  def compact(u, ref) do
    pair = Enum.sort(Enum.map(u["objects"], & &1["identity"]))

    key =
      case u["reported"]["CONJUNCTION_ID"] do
        id when is_binary(id) -> ["explicit", u["originator"], id]
        _ -> ["fallback", [u["originator"], pair]]
      end

    r =
      Map.take(
        u,
        ~w(originator member creation_tai_s message_id tca_tai_s quality tier tier_floor selected_pc)
      )
      |> Map.put("reported", Map.take(u["reported"], ["MISS_DISTANCE"]))
      |> Map.merge(%{
        review: Assessment.review?(u),
        assumed: "covariance_assumed" in u["flags"],
        ref: ref,
        pair: pair
      })

    {key, pair, u["tca_tai_s"], r}
  end

  def group(updates, tol, analysis) do
    {events, history} = plan(Enum.map(updates, &compact(&1, &1)), tol, analysis, nil)
    rows = Enum.group_by(history, &elem(&1, 0), fn {_, _, r} -> r.ref end)
    Enum.map(events, fn {e, _} -> Map.put(e, "updates", Map.fetch!(rows, e["event_id"])) end)
  end

  def plan(input, tol, analysis, ctx) do
    rows =
      input
      |> Sort.sort(ctx)
      |> Stream.transform(nil, fn {key, _, t, r}, prev ->
        explicit = hd(key) == "explicit"

        {id, anchor, flags} =
          case prev do
            {^key, id, a, _} when explicit or t - a <= tol ->
              {id, a, []}

            other ->
              id = Encoding.content_digest(if explicit, do: key, else: key ++ [t])

              flags =
                case other do
                  {^key, old, _, last} when t - last <= tol ->
                    [{old, "ambiguous_grouping"}, {id, "ambiguous_grouping"}]

                  _ ->
                    []
                end

              {id, t, flags}
          end

        order = {r["creation_tai_s"], r["message_id"], r["member"]}
        {[{id, order, Map.put(r, :method, hd(key))} | flags], {key, id, anchor, t}}
      end)

    # Record which identities occur while writing the history run. A
    # collection with one identity method has no cross-method windows.
    {assigned, {methods, ambiguous?}} =
      Sort.capture(ctx, fn acc, emit ->
        Enum.reduce(rows, {acc, {nil, false}}, fn
          {_, _, r} = row, {a, {method, flag}} ->
            method = if method in [nil, r.method], do: r.method, else: :both
            {emit.(row, a), {method, flag}}

          row, {a, {method, _}} ->
            {emit.(row, a), {method, true}}
        end)
      end)

    history = Stream.filter(assigned, &(tuple_size(&1) == 3))
    ambiguous = if ambiguous?, do: Stream.filter(assigned, &(tuple_size(&1) == 2)), else: []
    summaries = Sort.groups(history, &elem(&1, 0), &start/1, &add/2, &summary(&1, analysis))

    events =
      if methods == :both or ambiguous? do
        overlap = if methods == :both, do: mixed(history, tol, ctx), else: []

        Stream.concat([ambiguous, overlap, summaries])
        |> Sort.sort(ctx)
        |> Sort.groups(
          &elem(&1, 0),
          fn x -> collect(x, {nil, []}) end,
          &collect/2,
          &finish_event/1
        )
      else
        Stream.map(summaries, fn {_, event} -> finish_event({event, []}) end)
      end

    {if(ctx, do: events, else: Enum.to_list(events)), history}
  end

  defp finish_event({{e, assumed}, flags}) do
    flags = Enum.sort(Enum.uniq(flags ++ e["flags"]))
    {%{e | "flags" => flags, "review_required" => flags != [] or e["review_required"]}, assumed}
  end

  defp collect({_, flag}, {e, flags}) when is_binary(flag), do: {e, Enum.uniq([flag | flags])}
  defp collect({_, event}, {_, flags}), do: {event, flags}

  # Per pair and identity method, sweep starts before queries at equal times.
  # The furthest end seen suffices even for arbitrarily many nested windows.
  defp mixed(history, tol, ctx) do
    history
    |> Stream.map(fn {id, _, r} -> {{r["originator"], r.pair}, id, r.method, r["tca_tai_s"]} end)
    |> Sort.sort(ctx)
    |> Sort.groups(
      fn {p, id, _, _} -> {p, id} end,
      fn {p, id, m, t} -> {p, id, m, t, t} end,
      fn {_, _, _, t}, {p, id, m, lo, _} -> {p, id, m, lo, t} end,
      &Function.identity/1
    )
    |> Stream.flat_map(fn {p, id, m, lo, hi} ->
      explicit = m == "explicit"
      [{{p, explicit}, lo, 0, hi, id}, {{p, not explicit}, hi + tol, 1, lo - tol, id}]
    end)
    |> Sort.sort(ctx)
    |> Stream.transform(nil, fn {key, _, kind, v, id}, acc ->
      last =
        case acc do
          {^key, last} -> last
          _ -> nil
        end

      cond do
        kind == 0 -> {[], {key, if(last, do: max(last, v), else: v)}}
        is_number(last) and last >= v -> {[{id, "mixed_identity_overlap"}], acc}
        true -> {[], acc}
      end
    end)
  end

  defp start({id, _, r}) do
    t = r["tca_tai_s"]

    %{
      id: id,
      first: r["member"],
      latest: r,
      previous: nil,
      peak: if(is_number(r["selected_pc"]), do: r, else: %{}),
      lo: t,
      hi: t,
      count: 1,
      assumed: r.assumed,
      conflict: false
    }
  end

  defp add({_, _, r}, a) do
    t = r["tca_tai_s"]
    pc = r["selected_pc"]

    peak =
      if is_number(pc) and (is_nil(a.peak["selected_pc"]) or pc > a.peak["selected_pc"]),
        do: r,
        else: a.peak

    %{
      a
      | latest: r,
        previous: a.latest,
        peak: peak,
        lo: min(a.lo, t),
        hi: max(a.hi, t),
        count: a.count + 1,
        assumed: a.assumed or r.assumed,
        conflict: a.conflict or a.latest.pair != r.pair
    }
  end

  defp summary(a, analysis) do
    r = a.latest

    event = %{
      "event_id" => a.id,
      "identity_method" => r.method,
      "originator" => r["originator"],
      "flags" => if(a.conflict, do: ["conjunction_id_pair_conflict"], else: []),
      "review_required" => r.review,
      "tca_span_tai_s" => [a.lo, a.hi],
      "tca_passed" => r["tca_tai_s"] <= analysis,
      "change" => delta(a.previous, r),
      "update_count" => a.count,
      "first_member" => a.first,
      "latest_member" => r["member"],
      "tier" => r["tier"],
      "tier_floor" => r["tier_floor"],
      "latest_quality" => r["quality"],
      "latest_pc" => r["selected_pc"],
      "max_pc" => a.peak["selected_pc"],
      "max_member" => a.peak["member"]
    }

    {a.id, {event, a.assumed}}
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
