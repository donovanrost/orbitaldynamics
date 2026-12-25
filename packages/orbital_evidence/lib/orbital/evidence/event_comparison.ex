defmodule Orbital.Evidence.EventComparison do
  @moduledoc """
  Compares independent event sequences in one time scale and closed window.
  Pass a string-keyed policy per kind. Rows stay ordered within each kind.
  The matcher maximizes cardinality, then minimizes total absolute time error,
  breaking ties by earliest final reference and observed indices recursively.

  Timing budgets add absolute seconds to a geometric allowance divided by the
  reference crossing speed. Unpaired crossings are classified in priority order
  as direction mismatch, duplicate, guarded edge, reference grazing or unmatched.
  Only guarded edges, shallow missing references and explicitly clipped endpoints
  are excused. Invalid inputs return an error, numerical failures return evidence.
  """
  alias __MODULE__.Matching

  defmodule Event do
    @moduledoc "One boundary. The comparison assigns zero-based source indices before grouping."
    @enforce_keys [:kind, :direction, :epoch_s]
    defstruct [
      :kind,
      :direction,
      :epoch_s,
      :margin,
      :rate,
      :peak,
      :duration_s,
      :bracket_s,
      :truncated,
      :source_index
    ]

    @type t :: %__MODULE__{
            kind: String.t(),
            direction: :entry | :exit | :extremum,
            epoch_s: number(),
            margin: number() | nil,
            rate: number() | nil,
            peak: number() | nil,
            duration_s: number() | nil,
            bracket_s: {number(), number()} | nil,
            truncated: :start | :end | nil,
            source_index: non_neg_integer() | nil
          }
  end

  @spec compare([Event.t()], [Event.t()], map(), {number(), number()}, String.t()) ::
          {:ok, map()} | {:error, term()}
  def compare(reference, observed, policies, {a, b} = window, scale) do
    unless finite?(a) and finite?(b) and a < b and text?(scale) and is_map(policies) and
             map_size(policies) > 0,
           do: invalid(:comparison)

    for {kind, p} <- policies, do: validate_policy(kind, p)
    ref = group(reference, policies, window, :reference)
    obs = group(observed, policies, window, :observed)

    rules =
      Map.new(policies, fn {kind, p} ->
        {kind, rule(Map.get(ref, kind, []), Map.get(obs, kind, []), p, window)}
      end)

    {:ok,
     %{
       "schema_contract" => "event_comparison.v1",
       "schema_version" => 1,
       "start_s" => a,
       "end_s" => b,
       "time_scale" => scale,
       "rules" => rules,
       "status" => status(Enum.all?(rules, fn {_, r} -> r["status"] == "pass" end))
     }}
  rescue
    ArithmeticError -> {:error, :numeric_range}
  catch
    {:invalid, reason} -> {:error, reason}
  end

  defp invalid(reason), do: throw({:invalid, reason})
  defp text?(s), do: is_binary(s) and String.valid?(s) and String.trim(s) != ""
  defp finite?(x), do: is_number(x) and abs(x) <= 1.7976931348623157e308
  defp positive?(x), do: finite?(x) and x > 0
  defp status(true), do: "pass"
  defp status(false), do: "fail"

  @keys ~w(rationale pairing_bound_s absolute_s geometric max_bracket_s expect_empty edge_guard_s grazing_margin direction_source)
  defp validate_policy(kind, p) do
    unless text?(kind) and is_map(p) and Map.keys(p) -- @keys == [] and text?(p["rationale"]) and
             positive?(p["pairing_bound_s"]) and
             (Map.has_key?(p, "absolute_s") or Map.has_key?(p, "geometric")) and
             Enum.all?(p, fn
               {"geometric", %{"value" => v, "unit" => u} = g} ->
                 map_size(g) == 2 and positive?(v) and text?(u)

               {"geometric", _} ->
                 false

               {"absolute_s", s} ->
                 positive?(s) and s < p["pairing_bound_s"]

               {"expect_empty", v} ->
                 is_boolean(v)

               {"direction_source", v} ->
                 text?(v)

               {k, v} when k in ~w(max_bracket_s edge_guard_s grazing_margin) ->
                 positive?(v)

               _ ->
                 true
             end),
           do: invalid({:policy, kind})
  end

  defp group(rows, policies, {a, b}, side) when is_list(rows) do
    Enum.with_index(rows)
    |> Enum.reduce(%{}, fn
      {%Event{} = e, i}, acc ->
        prev = Map.get(acc, e.kind, [])

        unless Map.has_key?(policies, e.kind) and e.direction in [:entry, :exit, :extremum] and
                 finite?(e.epoch_s) and e.epoch_s >= a and e.epoch_s <= b and
                 (prev == [] or hd(prev).epoch_s <= e.epoch_s) and
                 Enum.all?([e.rate, e.margin, e.peak, e.duration_s], &(is_nil(&1) or finite?(&1))) and
                 (is_nil(e.duration_s) or e.duration_s >= 0) and
                 (is_nil(e.margin) or e.margin >= 0) and
                 valid_bracket?(e.bracket_s) and
                 (is_nil(e.truncated) or
                    (e.truncated == :start and e.direction == :entry and e.epoch_s == a) or
                    (e.truncated == :end and e.direction == :exit and e.epoch_s == b)),
               do: invalid({side, i})

        Map.put(acc, e.kind, [%{e | source_index: i} | prev])

      {_, i}, _ ->
        invalid({side, i})
    end)
    |> Map.new(fn {k, v} -> {k, Enum.reverse(v)} end)
  end

  defp group(_, _, _, side), do: invalid(side)
  defp valid_bracket?(nil), do: true
  defp valid_bracket?({a, b}), do: finite?(a) and finite?(b)
  defp valid_bracket?(_), do: false

  defp rule(ref, obs, p, window) do
    {rs, rt} = Enum.split_with(ref, &is_nil(&1.truncated))
    {os, ot} = Enum.split_with(obs, &is_nil(&1.truncated))
    {matches, rc, oc} = Matching.match(rs, os, p["pairing_bound_s"])
    pairs = for {r, o} <- matches, do: pair(r, o, p, rc, oc)
    {pr, po} = Enum.unzip(matches)
    mr = remaining(rs, pr)
    mo = remaining(os, po)
    missing = classify(mr, mo, pr, rc, p, window, true)
    extra = classify(mo, mr, po, oc, p, window, false)
    empty = ref == [] and obs == []

    ok =
      if p["expect_empty"] == true,
        do: empty,
        else:
          not empty and Enum.all?(pairs, &(&1["status"] == "pass")) and
            Enum.all?(missing ++ extra, & &1["allowed"])

    %{
      "policy" => p,
      "status" => status(ok),
      "pairs" => pairs,
      "missing" => missing,
      "extra" => extra,
      "truncated_reference" => Enum.map(rt, &truncated/1),
      "truncated_observed" => Enum.map(ot, &truncated/1),
      "reference_count" => length(ref),
      "observed_count" => length(obs),
      "paired_count" => length(pairs),
      "truncated_count" => length(rt) + length(ot),
      "missing_counts" => counts(missing),
      "extra_counts" => counts(extra)
    }
    |> summary(pairs, empty, p)
  end

  defp summary(row, [], true, p),
    do: Map.put(row, "reason", if(p["expect_empty"], do: "empty_expected", else: "empty"))

  defp summary(row, [], _, _), do: row

  defp summary(row, pairs, _, _) do
    worst = Enum.max_by(pairs, & &1["absolute_error_s"])

    row =
      Map.merge(row, %{
        "max_absolute_error_s" => worst["absolute_error_s"],
        "worst_error_index" => worst["reference"]["source_index"]
      })

    case pairs
         |> Enum.filter(&Map.has_key?(&1, "ratio"))
         |> Enum.max_by(& &1["ratio"], fn -> nil end) do
      nil -> row
      w -> Map.put(row, "worst_ratio_index", w["reference"]["source_index"])
    end
  end

  defp remaining(rows, paired) do
    indices = MapSet.new(paired, & &1.source_index)
    Enum.reject(rows, &MapSet.member?(indices, &1.source_index))
  end

  defp counts(rows) do
    n = Enum.count(rows, & &1["allowed"])
    %{"allowed" => n, "failed" => length(rows) - n}
  end

  defp truncated(e), do: %{"event" => encode(e, 0), "reason" => "truncated", "allowed" => true}
  defp classify([], _, _, _, _, _, _), do: []

  defp classify(rows, other, paired, candidates, p, {a, b}, reference?) do
    opposite = Matching.nearby(rows, other, p["pairing_bound_s"], &(&1 != &2))
    dup = Matching.nearby(rows, paired, p["pairing_bound_s"], &(&1 == &2))

    for e <- rows do
      reason =
        cond do
          MapSet.member?(opposite, e.source_index) ->
            "direction_mismatch"

          MapSet.member?(dup, e.source_index) ->
            "duplicate"

          p["edge_guard_s"] && min(e.epoch_s - a, b - e.epoch_s) <= p["edge_guard_s"] ->
            "edge"

          reference? and is_number(e.margin) and is_number(p["grazing_margin"]) and
              e.margin < p["grazing_margin"] ->
            "grazing"

          true ->
            "unmatched"
        end

      %{
        "event" => encode(e, Map.get(candidates, e.source_index, 0)),
        "reason" => reason,
        "allowed" => reason in ["grazing", "edge"]
      }
    end
  end

  defp pair(r, o, p, rc, oc) do
    delta = o.epoch_s - r.epoch_s

    bracket =
      case {p["max_bracket_s"], o.bracket_s} do
        {nil, _} -> nil
        {limit, {a, b}} -> a <= o.epoch_s and o.epoch_s <= b and b - a <= limit
        _ -> false
      end

    row = %{
      "reference" => encode(r, rc[r.source_index]),
      "observed" => encode(o, oc[o.source_index]),
      "signed_error_s" => delta,
      "absolute_error_s" => abs(delta)
    }

    row = if is_nil(bracket), do: row, else: Map.put(row, "root_bracket_passed", bracket)

    case tolerance(p, r.rate) do
      {:error, reason} ->
        Map.merge(row, %{"status" => "fail", "reason" => reason})

      t ->
        Map.merge(row, %{
          "tolerance_s" => t,
          "ratio" => abs(delta) / t,
          "status" => status(bracket != false and abs(delta) <= t)
        })
    end
  end

  defp tolerance(%{"geometric" => g} = p, rate) do
    if is_nil(rate) or rate == 0 do
      {:error, "rate_unavailable"}
    else
      t = Map.get(p, "absolute_s", 0) + g["value"] / abs(rate)
      if positive?(t) and t < p["pairing_bound_s"], do: t, else: {:error, "invalid_tolerance"}
    end
  rescue
    ArithmeticError -> {:error, "invalid_tolerance"}
  end

  defp tolerance(p, _), do: p["absolute_s"]

  defp encode(e, n) do
    base = %{
      "source_index" => e.source_index,
      "direction" => Atom.to_string(e.direction),
      "epoch_s" => e.epoch_s,
      "candidate_count" => n
    }

    Enum.reduce([:margin, :rate, :duration_s, :peak, :truncated, :bracket_s], base, fn k, acc ->
      case Map.fetch!(e, k) do
        nil -> acc
        {a, b} -> Map.put(acc, "bracket_s", [a, b])
        v when is_atom(v) -> Map.put(acc, "truncated", Atom.to_string(v))
        v -> Map.put(acc, Atom.to_string(k), v)
      end
    end)
  end
end
