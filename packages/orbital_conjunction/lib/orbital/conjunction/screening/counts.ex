defmodule Orbital.Conjunction.Screening.Counts do
  @moduledoc false
  @zero %{"skipped" => 0, "evaluated" => 0}
  def new do
    %{
      "members" => %{},
      "events" => 0,
      "quality" => %{},
      "tiers" => %{},
      "review_required" => 0,
      "assumed_updates" => 0,
      "assumed_events" => 0,
      "diagnostics" => %{"max_probability" => @zero, "offset_variation" => @zero}
    }
  end

  def diagnostics(u) do
    r = u["recomputed"]

    basic =
      for key <- ~w(max_probability offset_variation),
          d = r[key],
          is_map(d),
          do: {key, if(d["status"] == "skipped", do: "skipped", else: "evaluated")}

    case r["pc3d"] do
      nil ->
        basic

      d ->
        flags =
          for {key, true} <- [
                {"skipped", d["status"] == "skipped"},
                {"evaluated", d["evaluations"] > 0},
                {"usage_failures", d["usage"]["status"] != "converged"},
                {"triggered", d["trigger"] not in [[], ["requested"]]}
              ],
              do: {"pc3d", key}

        [:pc3d | flags ++ basic]
    end
  end

  def update(c, assumed, ds) do
    d =
      Enum.reduce(ds, c["diagnostics"], fn
        :pc3d, d ->
          Map.put_new(d, "pc3d", Map.merge(@zero, %{"triggered" => 0, "usage_failures" => 0}))

        {k, v}, d ->
          update_in(d, [k, v], &(&1 + 1))
      end)

    %{c | "diagnostics" => d, "assumed_updates" => c["assumed_updates"] + bit(assumed)}
  end

  def event({e, assumed}, c) do
    %{
      c
      | "events" => c["events"] + 1,
        "assumed_events" => c["assumed_events"] + bit(assumed),
        "review_required" => c["review_required"] + bit(e["review_required"]),
        "quality" => inc(c["quality"], e["latest_quality"]),
        "tiers" => inc(c["tiers"], e["tier"])
    }
  end

  def inc(m, k), do: Map.update(m, k, 1, &(&1 + 1))
  defp bit(true), do: 1
  defp bit(false), do: 0
end
