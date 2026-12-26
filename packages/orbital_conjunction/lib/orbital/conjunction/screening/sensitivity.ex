defmodule Orbital.Conjunction.Screening.Sensitivity do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Conjunction.Screening.Policy

  def groups(_, _, nil), do: []

  def groups(candidates, selected, _) do
    candidates
    |> Enum.reject(fn {_, m} -> m == selected end)
    |> Enum.sort()
    |> Enum.group_by(
      fn {_, m} -> if is_integer(m) and m == m * 1.0, do: m * 1.0, else: m end,
      &elem(&1, 0)
    )
    |> Enum.sort()
  end

  def evidence({:error, reason}), do: %{"error" => error(reason)}

  def evidence({:ok, r}) do
    row = %{"pc" => r.probability, "remediated?" => r.remediated?}

    if r.pc3d,
      do: Map.put(row, "pc3d", Encoding.encode_value(Map.take(r.pc3d, [:status, :reason, :nc]))),
      else: row
  end

  defp error(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp error(reason), do: inspect(reason)

  def attach(u, groups, results, p) do
    if p["radius_sensitivity"] do
      sensitivity = summarize(u, groups, results, p)
      u = put_in(u, ["radius", "sensitivity"], sensitivity)

      if sensitive?(sensitivity),
        do: Map.update!(u, "flags", &Enum.sort(["radius_tier_sensitive" | &1])),
        else: u
    else
      u
    end
  end

  defp summarize(u, groups, results, p) do
    rows =
      Enum.zip_with(groups, results, fn {m, sources}, raw ->
        selection =
          Policy.selection(
            p,
            u["reported"]["COLLISION_PROBABILITY"],
            raw["pc"],
            u["reported"]["MISS_DISTANCE"],
            m
          )

        row =
          raw
          |> Map.merge(selection)
          |> Map.merge(%{
            "m" => m,
            "sources" => sources,
            "tier_crossing" => crossing?(selection["tier"], u["tier"])
          })

        if p["radius_sensitivity"]["pc3d"] == "when_evaluated" do
          Map.put(row, "pc3d", compare3d(raw, u["recomputed"]["pc3d"], p))
        else
          row
        end
      end)

    %{
      "alternatives" => rows,
      "tier_crossings" => for(row <- rows, row["tier_crossing"], s <- row["sources"], do: s),
      "pc3d_tier_crossings" =>
        for(row <- rows, row["pc3d"]["tier_crossing"], s <- row["sources"], do: s)
    }
  end

  defp sensitive?(s), do: s["tier_crossings"] != [] or s["pc3d_tier_crossings"] != []
  defp crossing?(a, b), do: a in ~w(low elevated high) and b in ~w(low elevated high) and a != b

  defp compare3d(row, selected, p) do
    cond do
      row["error"] ->
        %{"status" => "skipped", "reason" => "alternative_unavailable"}

      !selected["lebedev_points"] ->
        %{"status" => "skipped", "reason" => "selected_not_evaluated"}

      row["pc3d"]["status"] == "converged" ->
        tier = Policy.nc_tier(p, row["pc3d"]["nc"])
        reference = if selected["status"] == "converged", do: Policy.nc_tier(p, selected["nc"])
        Map.merge(row["pc3d"], %{"tier" => tier, "tier_crossing" => crossing?(tier, reference)})

      true ->
        row["pc3d"]
    end
  end

  def valid?(u, p) do
    radius = u["radius"]
    flagged = "radius_tier_sensitive" in u["flags"]

    if p["radius_sensitivity"] do
      candidates = radius["candidates_m"]
      source = Enum.find(p["radius_sources"], &Map.has_key?(candidates, &1))
      groups = groups(candidates, candidates[source], true)
      actual = Encoding.stringify_keys(radius["sensitivity"])
      rows = actual["alternatives"]

      nc =
        p["radius_sensitivity"]["pc3d"] == "when_evaluated" &&
          u["recomputed"]["pc3d"]["lebedev_points"]

      Enum.all?(candidates, fn {_, m} -> is_number(m) and m >= 0 end) and
        source == Encoding.stringify_keys(radius["source"]) and
        candidates[source] == Encoding.stringify_keys(radius["m"]) and
        length(rows) == length(groups) and Enum.all?(rows, &valid_row?(&1, nc)) and
        actual == summarize(u, groups, Enum.map(rows, &raw/1), p) and
        flagged == sensitive?(actual)
    else
      not Map.has_key?(radius, "sensitivity") and not flagged
    end
  rescue
    _ -> false
  end

  defp raw(row) do
    data = Map.take(row, ~w(pc error remediated?))

    if row["pc3d"] && row["pc3d"]["status"] != "skipped",
      do: Map.put(data, "pc3d", Map.take(row["pc3d"], ~w(status nc reason))),
      else: data
  end

  defp valid_row?(%{"error" => e} = row, _),
    do:
      is_binary(e) and not Map.has_key?(row, "pc") and not Map.has_key?(row, "remediated?") and
        (is_nil(row["pc3d"]) or row["pc3d"]["status"] == "skipped")

  defp valid_row?(%{"pc" => v, "remediated?" => r} = row, nc)
       when is_number(v) and v >= 0 and v <= 1 and is_boolean(r) do
    if nc do
      case row["pc3d"] do
        %{"status" => "converged", "nc" => n} ->
          is_number(n) and n >= 0

        %{"status" => s, "reason" => why} = m ->
          s in ~w(unavailable unconverged) and is_binary(why) and not Map.has_key?(m, "nc")

        _ ->
          false
      end
    else
      row["pc3d"] == nil or row["pc3d"]["status"] == "skipped"
    end
  end

  defp valid_row?(_, _), do: false
end
