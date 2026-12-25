defmodule Orbital.Evidence.EventComparisonTest do
  use ExUnit.Case, async: true
  alias Orbital.Evidence.EventComparison, as: C
  alias C.Event
  alias Orbital.Artifact.Catalog

  @policy %{"pairing_bound_s" => 5, "absolute_s" => 1, "rationale" => "Synthetic timing budget"}
  defp e(t, d \\ :entry), do: %Event{kind: "access", direction: d, epoch_s: t}
  defp compare(r, o, p \\ @policy), do: C.compare(r, o, %{"access" => p}, {0, 100}, "TAI")

  defp rule(r, o, opts \\ %{}) do
    {:ok, report} = compare(r, o, Map.merge(@policy, opts))
    assert {:ok, _} = Catalog.validate(report)
    report["rules"]["access"]
  end

  test "uniform shifts stay paired on both sides of the timing limit" do
    ref = [e(10), e(20, :exit), e(30)]

    for {delta, status} <- [{0.5, "pass"}, {1, "pass"}, {2, "fail"}, {5, "fail"}] do
      r = rule(ref, Enum.map(ref, &%{&1 | epoch_s: &1.epoch_s + delta}))
      assert r["status"] == status
      assert r["missing"] == [] and r["extra"] == []
      assert length(r["pairs"]) == length(ref)

      for pair <- r["pairs"] do
        assert pair["signed_error_s"] === delta
        assert pair["status"] == status
        refute Map.has_key?(pair, "root_bracket_passed")
      end
    end
  end

  test "sparse matching agrees with exhaustive ordered matchings including ties" do
    :rand.seed(:exsss, {23, 44, 567})

    rows = fn ->
      for _ <- 1..:rand.uniform(5), do: e(:rand.uniform(10), Enum.random([:entry, :exit]))
    end

    for _ <- 1..500 do
      ref = Enum.sort_by(rows.(), & &1.epoch_s)
      obs = Enum.sort_by(rows.(), & &1.epoch_s)
      {:ok, artifact} = compare(ref, obs)

      actual =
        for pair <- artifact["rules"]["access"]["pairs"] do
          {pair["reference"]["source_index"], pair["observed"]["source_index"],
           pair["absolute_error_s"]}
        end

      expected =
        matchings(Enum.with_index(ref), Enum.with_index(obs))
        |> Enum.min_by(fn pairs ->
          {-length(pairs), Enum.sum_by(pairs, &elem(&1, 2)), Enum.reverse(pairs)}
        end)

      assert actual == expected
    end
  end

  # Enumerate each matching once by skipping the next reference or choosing
  # any eligible observation and recurring on the two remaining suffixes.
  defp matchings([], _), do: [[]]

  defp matchings([{r, i} | rs], obs) do
    paired =
      for {{o, j}, offset} <- Enum.with_index(obs),
          r.direction == o.direction,
          d = abs(r.epoch_s - o.epoch_s),
          d <= @policy["pairing_bound_s"],
          tail <- matchings(rs, Enum.drop(obs, offset + 1)),
          do: [{i, j, d} | tail]

    matchings(rs, obs) ++ paired
  end

  test "cardinality comes before proximity, then total error, then earliest endpoint" do
    r = rule([e(0), e(4)], [e(3), e(7)], %{"absolute_s" => 3.5})
    assert r["status"] == "pass"
    assert Enum.map(r["pairs"], & &1["signed_error_s"]) == [3, 3]
    assert List.last(r["pairs"])["reference"]["candidate_count"] == 2

    for {times, index} <- [{[9, 11], 0}, {[9, 10], 1}, {[10, 10], 0}] do
      r = rule([e(10)], Enum.map(times, &e/1))
      assert hd(r["pairs"])["observed"]["source_index"] == index
      assert [%{"reason" => "duplicate", "allowed" => false}] = r["extra"]
      assert r["status"] == "fail"
    end

    assert rule([e(10)], [e(8)])["status"] == "fail"
  end

  test "direction, order and coverage cannot be repaired by pairing" do
    r = rule([e(1), e(20, :exit)], [e(1, :exit), e(20)], %{"edge_guard_s" => 2})
    assert Enum.all?(r["missing"] ++ r["extra"], &(&1["reason"] == "direction_mismatch"))
    assert r["status"] == "fail"
    cross = rule([e(1), e(2, :exit)], [e(1, :exit), e(2)])
    assert cross["paired_count"] == 1 and cross["status"] == "fail"

    for bad <- [
          [e(20, :exit), e(10)],
          [e(-1)],
          [e(101)],
          [e(1, :unknown)],
          [%{e(1) | kind: "unknown"}]
        ] do
      assert {:error, _} = compare([], bad)
    end

    assert rule([e(1)], [])["status"] == "fail"
    assert rule([e(1)], [], %{"edge_guard_s" => 1})["status"] == "pass"
  end

  test "only declared endpoint clips are excluded" do
    clips = [%{e(0) | truncated: :start}, %{e(100, :exit) | truncated: :end}]
    r = rule(clips, clips)
    assert r["truncated_count"] == 4 and r["paired_count"] == 0 and r["status"] == "pass"

    for bad <- [
          %{e(1) | truncated: :start},
          %{e(0, :exit) | truncated: :start},
          %{e(100) | truncated: :end}
        ] do
      assert {:error, _} = compare([bad], [])
    end
  end

  test "only a missing shallow reference can be excused" do
    p = %{"grazing_margin" => 1}
    shallow = %{e(1) | margin: 0.5, peak: 5, duration_s: 1}
    assert rule([shallow], [], p)["status"] == "pass"
    assert rule([], [shallow], p)["status"] == "fail"
    for m <- [nil, 1, 2], do: assert(rule([%{shallow | margin: m}], [], p)["status"] == "fail")
    assert rule([], [])["reason"] == "empty"
    assert rule([], [], %{"expect_empty" => true})["reason"] == "empty_expected"
  end

  test "rate is reference-owned and brackets are independent" do
    p = %{"geometric" => %{"value" => 2, "unit" => "deg"}}
    o = %{e(12) | rate: 0.001}

    for rate <- [nil, 0, 0.1] do
      r = rule([%{e(10) | rate: rate}], [o], p)

      assert hd(r["pairs"])["reason"] ==
               if(rate == 0.1, do: "invalid_tolerance", else: "rate_unavailable")
    end

    assert {:error, _} = compare([%{e(10) | rate: :infinity}], [o], Map.merge(@policy, p))
    r = %{e(10) | rate: -2}
    assert hd(rule([r], [o], p)["pairs"])["ratio"] == 1

    assert {:ok, %{"status" => "fail"}} =
             compare([r], [o], Map.merge(Map.delete(@policy, "absolute_s"), p))

    assert {:error, _} = compare([], [], Map.put(@policy, "absolute_s", 5))

    for br <- [nil, {9, 11}, {9, 9.5}, {11, 10}] do
      assert rule([r], [%{r | bracket_s: br}], %{"max_bracket_s" => 1})["status"] == "fail"
    end

    assert %{"status" => "pass", "pairs" => [%{"root_bracket_passed" => true}]} =
             rule([r], [%{r | bracket_s: {10, 11}}], %{"max_bracket_s" => 1})
  end

  test "replay rejects changed residuals, counts and verdicts" do
    {:ok, a} = compare([e(1)], [e(2)])

    for bad <- [
          put_in(a, ["status"], "fail"),
          put_in(a, ["rules", "access", "paired_count"], 3),
          put_in(a, ["rules", "access", "pairs", Access.at(0), "signed_error_s"], 0)
        ] do
      assert {:error, _} = Catalog.validate(bad)
    end
  end

  test "separated random crossings recover every original index" do
    :rand.seed(:exsss, {17, 21, 42})

    for _ <- 1..20 do
      ref = for i <- 0..6, do: e(5 + 14 * i + :rand.uniform())
      obs = for x <- ref, do: e(x.epoch_s + 8 * :rand.uniform() - 4)

      assert Enum.map(rule(ref, obs)["pairs"], & &1["observed"]["source_index"]) ==
               Enum.to_list(0..6)
    end
  end
end
