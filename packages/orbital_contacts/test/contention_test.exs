defmodule Orbital.Contacts.ContentionTest do
  use ExUnit.Case, async: true
  alias Orbital.Contacts.ContactPlanning.{ContactAllocation, ContactContention}
  alias Orbital.Contacts.CapacityCase

  defp row(id, station, start, stop) do
    %{
      "id" => id,
      "ground_station_id" => station,
      "starts_at_s" => start * 1.0,
      "ends_at_s" => stop * 1.0,
      "type" => "downlink",
      "spacecraft_id" => "sat"
    }
  end

  test "public reports and calendar allocation retain complete evidence" do
    {rows, network} = CapacityCase.ground(2)

    {annotated, report} =
      ContactContention.annotate_contacts(rows ++ [nil, %{type: :tracking}, %{type: :slew}])

    resolution =
      ContactContention.resolution_report(annotated, report,
        policy: %{
          selection_rule: :highest_priority_highest_score,
          priority_overrides: %{"station_1_secondary" => 3}
        }
      )

    allocation = ContactAllocation.report(rows, network)
    assert length(allocation["reduced_capacity_pack_groups"]) == 2

    assert Enum.map([annotated, report, resolution, allocation], fn value ->
             :crypto.hash(:sha256, :erlang.term_to_binary(value, [:deterministic]))
             |> Base.encode16()
           end) == [
             "ACB7DB3F27451079BF9FFDD73367F7D1E687664C634E2AF311C863E7CD41C5ED",
             "BC289CDA65736983211B3EDA10FFB73C5D9BF7CDFEACBD43933BAB035590069C",
             "76251AA1162F0A1172BFC5D6A5466C9814E31E9A0C731CF232A328D5B5C85032",
             "3A8D4B6F98E8DEE46A577F8162A199CA64F3BED559788256C94B3B3FBBA8B83B"
           ]
  end

  test "raw station partitions, stable text filter and override collisions" do
    rows = for station <- [1, "1", ""], i <- 1..2, do: row("c#{i}", station, 0, 4)
    report = ContactContention.report(rows)
    groups = report["conflict_groups"]
    assert Enum.map(groups, & &1["ground_station_id"]) == [1, "", "1"]
    assert hd(groups)["id"] == List.last(groups)["id"]
    policy = %{priority_overrides: %{1 => 2, "1" => 3}}

    assert ContactContention.resolution_report(rows, report, policy: policy)["policy"][
             "priority_overrides"
           ] == %{"1" => 3.0}
  end

  test "external raw start order, fallback membership and empty group" do
    rows =
      for {id, t} <-
            Enum.zip(~w(a b c d e f), [
              "2",
              "10",
              nil,
              9_007_199_254_740_993,
              9_007_199_254_740_992,
              1.0
            ]),
          do: %{"id" => id, "starts_at_s" => t}

    groups = [
      %{"id" => "g", "source_contact_candidates" => rows},
      %{"id" => "h", "contact_ids" => ["x", "y"]},
      %{"id" => "i", "source_contact_candidates" => []}
    ]

    [g, h] =
      ContactContention.resolution_report(
        [row("x", "s", 2, 4), row("y", "s", 1, 4)],
        %{"conflict_groups" => Enum.take(groups, 2)},
        policy: %{selection_rule: :earliest_start_highest_score}
      )["recommendations"]

    assert g["selected_contact_id"] == "f"
    assert g["deferred_contact_ids"] == ~w(e d c b a)
    assert h["selected_contact_id"] == "y"

    assert_raise BadMapError, fn ->
      ContactContention.resolution_report([], %{"conflict_groups" => [List.last(groups)]})
    end
  end

  alias Orbital.Contacts.FrozenContention, as: Frozen

  @metrics ~w(contention_window_s total_contact_duration_s overlap_duration_s max_concurrent_contacts overlap_contact_pair_count)

  test "coarse grid agrees with the frozen sweep, pair enumeration and policy keys" do
    :rand.seed(:exsss, {4, 2, 1})

    for _ <- 1..5 do
      rows =
        for i <- 1..36 do
          start = :rand.uniform(10) - 5

          row("c#{i}", Enum.random(~w(a b c)), start, start + :rand.uniform(7) - 3)
          |> Map.merge(%{
            "direction" => Enum.random(~w(command downlink)),
            "score" => :rand.uniform(3) * 1.0,
            "spacecraft_id" => Enum.random(~w(p q r))
          })
          |> then(fn row ->
            if rem(i, 4) == 0,
              do: Map.put(row, "station_reservation_match_status", "matched"),
              else: row
          end)
          |> then(fn row -> if rem(i, 5) == 0, do: Map.put(row, "priority", 2.0), else: row end)
        end

      rows = [Map.put(hd(rows), "score", 9.0) | rows]
      report = ContactContention.report(rows)
      groups = report["conflict_groups"]

      actual =
        for g <- groups,
            do:
              {g["id"], g["source_contact_candidates"], g["duplicate_contact_ids"] || [],
               Map.take(g, @metrics)}

      assert Enum.sort(actual) === Frozen.groups(rows)
      overrides = %{"c3" => 8.0, "c7" => -2.0}

      for rule <- ContactContention.capabilities().resolution_selection_rules,
          ties <- [
            ~w(starts_at_s id),
            ~w(command_contact_priority station_reservation_priority ends_at_s),
            ~w(priority score contact_id),
            ~w(policy_contact_priority)
          ] do
        policy = %{selection_rule: rule, tie_breakers: ties, priority_overrides: overrides}

        recs =
          ContactContention.resolution_report(rows, report, policy: policy)["recommendations"]

        assert length(recs) == length(groups)

        for {g, r} <- Enum.zip(groups, recs) do
          ordered = Frozen.resolve(g["source_contact_candidates"], rule, ties, overrides)
          assert r["source_contact_candidates"] === ordered

          if Frozen.duplicates(ordered) == [] do
            assert [r["selected_contact_id"] | r["deferred_contact_ids"]] ==
                     Enum.map(ordered, & &1["id"])

            assert r["selection_reason"] == rule
          else
            assert r["selection_reason"] == "duplicate_contact_id_requires_operator_review"
            assert r["selected_contact_id"] == nil
            assert r["duplicate_contact_ids"] == Frozen.duplicates(ordered)
          end
        end
      end
    end
  end

  test "filtered ordinals and publication across large resource maps" do
    rows =
      for i <- 1..35, j <- 1..2, station <- ["a#{i}", "b#{i}"] do
        %{row("c#{i}-#{j}-#{station}", station, 0, 2) | "spacecraft_id" => "s#{i}"}
      end

    rows = rows ++ for i <- 1..35, j <- 1..2, do: row("extra#{i}-#{j}", "extra", 3 * i, 3 * i + 2)
    report = ContactContention.report(rows)
    assert report === ContactContention.report(Enum.reverse(rows))
    assert report["conflict_group_count"] == 140

    assert Enum.map(report["conflict_groups"], & &1["id"])
           |> Enum.filter(&String.starts_with?(&1, "station:extra:")) ==
             for(i <- 1..35, do: "station:extra:contention:#{i}")
  end

  test "opposite zero signs represent one instant, independent of map enumeration" do
    peaks =
      for {left, right} <- [{-0.0, 0.0}, {0.0, -0.0}] do
        rows = [
          row("bridge", "s", -2, 2),
          row("left", "s", -1, left),
          row("right", "s", right, 1)
        ]

        [group] = ContactContention.report(rows)["conflict_groups"]
        old = Frozen.TimingMetrics.build(rows)
        assert group["max_concurrent_contacts"] == 2
        assert group["overlap_contact_pair_count"] == 2
        assert Map.take(group, @metrics) == Map.put(old, "max_concurrent_contacts", 2)
        old["max_concurrent_contacts"]
      end

    assert Enum.sort(peaks) == [2, 3]
  end

  test "command and reservation evidence follow the declared priority and tie order" do
    command = Map.put(row("a", "s", 0, 2), "direction", "uplink")

    reserved =
      Map.merge(row("z", "s", 0, 2), %{"reservation_id" => "hold", "reservation_status" => "held"})

    rows = [reserved, command]
    report = ContactContention.report(rows)

    for {ties, id, source} <- [
          {["station_reservation_priority"], "z", "station_reservation_priority"},
          {["command_contact_priority"], "a", "command_contact_priority"}
        ] do
      policy = %{selection_rule: :highest_priority_highest_score, tie_breakers: ties}

      [choice] =
        ContactContention.resolution_report(rows, report, policy: policy)["recommendations"]

      assert choice["selected_contact_id"] == id
      assert choice["selected_priority"] === 1.0
      assert choice["selected_priority_source"] == source
    end
  end

  test "binary64 timing retains the original left-to-right accumulation" do
    rows = [
      row("a", "s", 0.1, 5.1),
      row("b", "s", 0.2, 3.3),
      row("c", "s", 1.3, 3.4),
      row("d", "s", 2.2, 4.1)
    ]

    [group] = ContactContention.report(rows)["conflict_groups"]

    assert :erlang.term_to_binary(Map.take(group, @metrics), [:deterministic]) ==
             :erlang.term_to_binary(Frozen.TimingMetrics.build(rows), [:deterministic])
  end

  test "boundary rejects an incomplete candidate and an unsupported rule" do
    assert_raise ArgumentError, fn -> ContactContention.Native.resolve([], "unknown", []) end

    assert_raise ArgumentError, fn ->
      ContactContention.Native.group([
        {:text, {0.0, 1.0, "", "", "", "s", "", "", "", "downlink"}}
      ])
    end
  end
end
