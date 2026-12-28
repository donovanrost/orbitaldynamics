defmodule Orbital.Resources.ShadowObservationTest do
  use ExUnit.Case, async: true

  import Orbital.Resources.ShadowStudy
  @numeric ~w(battery recorder pointing)
  @discrete ~w(mode payload approval floor suppressed conditions)
  @channels @numeric ++ @discrete
  @admission ~w(capacity_exceeded input_malformed version_mismatch authority_missing
    authorization_conflict ledger_unknown constraint_conflict)
  @codes Orbital.Resources.ShadowStudy.codes()
  @inhibits Enum.take(@codes, 20)
  @defers Enum.slice(@codes, 20, 8)
  setup_all do
    {rows, sequences} = load()
    cases = Map.new(rows, &{&1["id"], &1})
    assert map_size(cases) == length(rows)
    %{cases: cases, sequences: sequences}
  end

  test "catalogue exercises each reason in precedence order and covers the study", %{cases: cases} do
    rows = Map.values(cases)
    tags = Enum.flat_map(rows, & &1["tags"])

    assert ~w(threshold shortfall contact conflict restart expiry precedence authority duplicate stale
               missing widening laundering) -- Enum.uniq(tags) == []

    assert MapSet.new(Enum.flat_map(rows, & &1["reasons"])) == MapSet.new(@codes)

    for c <- rows do
      reasons = c["reasons"]
      assert reasons == Enum.filter(@codes, &(&1 in reasons))
      assert [primary | _] = reasons

      case c["shadow"] do
        "inhibit" -> assert primary in @inhibits
        "defer" -> assert primary in @defers
        "execute" -> assert reasons == ["ready"]
      end

      if primary != "ready", do: refute("ready" in reasons)

      assert Enum.all?(c["samples"], fn {_, sample} ->
               0 <= sample and sample <= hd(c["view"]["now"] || [c["truth"]["now"]])
             end)

      assert c["gate"] in ~w(inhibit defer execute)
      assert c["ground"] in ~w(inhibit defer execute)
      assert Map.keys(c["samples"]) |> Enum.sort() == Enum.sort(@channels)

      assert Map.keys(c["view"]) |> Enum.sort() ==
               Enum.sort(~w(now horizon error speed growth) ++ @channels)

      if c["envelope"]["integrity"] do
        for k <- ["now" | @numeric], c["view"][k] != nil do
          [lo, hi] = c["view"][k]
          assert 0 <= lo and lo <= c["truth"][k] and c["truth"][k] <= hi
        end

        for k <- @discrete, do: assert(c["view"][k] in [nil, c["truth"][k]])
      end
    end
  end

  test "constraint and clock labels have arithmetic witnesses", %{cases: cases} do
    for {id, c} <- cases do
      %{"grant" => g, "params" => p, "view" => v, "reasons" => reasons} = c
      latest = min(g["end"], g["expiry"]) - g["duration"]

      infeasible =
        latest < g["start"] or
          max(g["battery_reserve"], p["battery_floor"]) + g["energy"] > p["battery_capacity"] or
          max(g["free_reserve"], p["free_floor"]) + g["data"] > p["capacity"]

      assert "constraint_conflict" in reasons == infeasible, id

      if hd(reasons) not in @admission do
        case v["now"] do
          nil ->
            assert "clock_unknown" in reasons, id
            assert reasons -- ~w(already_recommended clock_unknown) == [], id

          [lo, hi] ->
            assert "clock_unknown" in reasons == hi - lo > min(g["width"], p["width"]), id
            assert "authority_expired" in reasons == hi >= g["expiry"], id
            assert "too_late" in reasons == hi > latest, id
            assert "window_not_open" in reasons == lo < g["start"], id
            assert "lease_lapsed" in reasons == hi >= v["horizon"], id
        end
      end
    end
  end

  test "alternating parabolas join with continuous velocity and miss every sampled peak", %{
    cases: cases
  } do
    row = cases["between-ticks"]
    # On even holds θ = 49900 + 800t(1-t), reverse the sign on odd holds.
    # End slopes are opposite, so alternating the sign makes each join C1.
    for k <- 0..9 do
      sign = if rem(k, 2) == 0, do: 1, else: -1
      angle = fn t -> 49900 + sign * 800 * t * (1 - t) end
      assert angle.(0) == angle.(1) and angle.(1) < row["grant"]["tracking"]
      if sign == 1, do: assert(angle.(0.5) == row["truth"]["tracking"])
    end

    assert row["truth"]["tracking"] > row["grant"]["tracking"]
  end

  test "adjacent integer boundary witnesses", %{cases: c} do
    for {a, b, margin} <- [
          {"energy", "energy-fail",
           fn x ->
             x["truth"]["battery"] - x["grant"]["energy"] - x["grant"]["battery_reserve"]
           end},
          {"space", "space-fail",
           fn x ->
             x["params"]["capacity"] - x["truth"]["recorder"] - x["grant"]["data"] -
               x["grant"]["free_reserve"]
           end},
          {"angle", "angle-fail", fn x -> x["grant"]["pointing"] - x["truth"]["pointing"] end},
          {"opening", "early", fn x -> x["truth"]["now"] - x["grant"]["start"] end},
          {"last", "late",
           fn x -> x["grant"]["end"] - x["grant"]["duration"] - x["truth"]["now"] end},
          {"expiry-before", "expiry-at",
           fn x -> x["grant"]["expiry"] - 1 - x["truth"]["now"] end},
          {"lease", "lapsed", fn x -> x["view"]["horizon"] - 1 - x["truth"]["now"] end},
          {"width", "wide",
           fn x ->
             [lo, hi] = x["view"]["now"]
             x["grant"]["width"] - (hi - lo)
           end},
          {"nominal", "revoked", fn x -> x["grant"]["sequence"] - 1 - x["truth"]["floor"] end}
        ] do
      assert {margin.(c[a]), margin.(c[b])} == {0, -1}
      unless a == "expiry-before", do: assert(c[a]["shadow"] == "execute")
      refute c[b]["shadow"] == "execute"
    end

    for k <- @channels do
      for {suffix, offset} <- [{"-limit", 0}, {"-stale", 1}] do
        x = c[k <> suffix]

        assert x["truth"]["now"] - x["samples"][k] ==
                 min(x["params"]["age"], x["grant"]["age"]) + offset

        assert x["shadow"] == "execute" == (offset == 0)
      end
    end

    assert Enum.map(~w(no-grant nominal two-grants), &c[&1]["envelope"]["count"]) == [0, 1, 2]
    assert c["expiry-after"]["truth"]["now"] == c["expiry-after"]["grant"]["expiry"] + 1
    assert c["missed-contact"]["unconfirmed_removal"] == 30_000_000
  end

  test "information loss cannot raise a hand label or erase failed integrity", %{cases: cases} do
    assert Enum.count(cases, fn {_, row} -> Map.has_key?(row, "base") end) == 39

    for {id, c} <- cases do
      assert "widening" in c["tags"] == Map.has_key?(c, "base")

      if c["base"] do
        a = Map.fetch!(cases, c["base"])
        assert widening?(a, c), id
        assert rank(c["shadow"]) <= rank(a["shadow"]), id
      end
    end

    refute widening?(cases["bad"], cases["deleted"])
    for key <- ~w(bad deleted), do: assert(cases[key]["reasons"] == ["input_malformed"])
  end

  defp widening?(a, b) do
    fixed = ~w(grant params envelope truth)

    a["envelope"]["integrity"] and Map.take(a, fixed) == Map.take(b, fixed) and
      (a["view"] != b["view"] or a["samples"] != b["samples"]) and
      Enum.all?(~w(error speed growth), &(b["view"][&1] >= a["view"][&1])) and
      b["view"]["horizon"] <= a["view"]["horizon"] and
      Enum.all?(@channels, &(b["samples"][&1] <= a["samples"][&1])) and
      Enum.all?(@discrete, &(b["view"][&1] in [nil, a["view"][&1]])) and
      Enum.all?(["now" | @numeric], &contains?(b["view"][&1], a["view"][&1]))
  end

  defp contains?(nil, _), do: true
  defp contains?([l, h], [x, y]), do: l <= x and h >= y
  defp contains?(_, nil), do: false

  test "replay sequences pin the grant, restart prior and labels", %{
    cases: cases,
    sequences: sequences
  } do
    for {key, expected} <- %{
          "offline" => ~w(execute execute),
          "live" => ~w(execute inhibit inhibit),
          "verified_restart" => ~w(defer execute),
          "defer_expiry" => ~w(defer inhibit)
        } do
      rows = Enum.map(sequences[key], &Map.fetch!(cases, &1))
      assert Enum.map(rows, & &1["shadow"]) == expected
      assert length(Enum.uniq_by(rows, & &1["grant"])) == 1

      assert Enum.map(rows, & &1["envelope"]["consumed"]) ==
               if(key == "live", do: [false, true, true], else: [false, false])

      assert Enum.map(rows, & &1["envelope"]["generation"]) ==
               if(key == "live", do: [1, 2, 2], else: [1, 1])
    end

    assert cases["nominal"]["samples"] == cases["duplicate"]["samples"]
    assert cases["new-sample"]["samples"] != cases["duplicate"]["samples"]
  end

  test "complete ground facts and independent gates bound every hand label", %{cases: cases} do
    assert Enum.frequencies_by(Map.values(cases), &(&1["shadow"] == &1["ground"])) ==
             %{true => 66, false => 34}

    for {id, c} <- cases do
      ground = ground(c)
      assert ground == c["ground"], id
      assert rank(c["shadow"]) <= rank(ground), id

      if c["shadow"] != ground do
        assert information_gap?(c), id
      end
    end
  end

  defp information_gap?(c) do
    t = c["truth"]
    v = c["view"]

    Enum.any?(c["reasons"], fn
      "lease_lapsed" -> v["horizon"] <= t["now"]
      r when r in ~w(clock_unknown too_late window_not_open) -> v["now"] != [t["now"], t["now"]]
      "discrete_unknown" -> Enum.any?(@discrete, &unknown?(c, &1))
      "battery_unknown" -> unknown?(c, "battery")
      "recorder_unknown" -> unknown?(c, "recorder")
      "pointing_unknown" -> unknown?(c, "pointing")
      "battery_shortfall" -> hd(v["battery"]) < t["battery"] or c["grant"]["drain"] > 0
      "recorder_shortfall" -> List.last(v["recorder"]) > t["recorder"] or c["params"]["fill"] > 0
      "tracking_insufficient" -> v["speed"] > 0 or v["growth"] > 0
      "pointing_insufficient" -> List.last(v["pointing"]) > t["pointing"]
      _ -> false
    end)
  end

  defp unknown?(c, k) do
    is_nil(c["view"][k]) or
      c["truth"]["now"] - c["samples"][k] > min(c["params"]["age"], c["grant"]["age"])
  end
end
