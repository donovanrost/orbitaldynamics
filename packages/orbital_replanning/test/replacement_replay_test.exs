defmodule Orbital.Replanning.ReplacementReplayTest do
  use ExUnit.Case, async: true
  import Orbital.Campaign.Planner.TestSupport

  # Fixed fixture: one target, one spacecraft, one station, no pressure.
  # Count every strictly better alternative instead of sorting by production keys.
  defp tournament(source, offers) do
    value = fn row ->
      shift = abs(row["starts_at_s"] - source["starts_at_s"])
      {row["score"] - 100.0 - shift / 100, shift, row["starts_at_s"], row["id"]}
    end

    for row <- offers, into: %{} do
      {score, shift, start, id} = value.(row)

      ahead =
        Enum.count(offers, fn other ->
          {points, movement, time, key} = value.(other)
          points > score or (points == score and {movement, time, key} < {shift, start, id})
        end)

      {ahead + 1, {id, score, shift}}
    end
  end

  defp replay(plan) do
    plan["activities"]
    |> Enum.sort_by(& &1["starts_at_s"])
    |> Enum.reduce({[], %{}}, fn source, {accepted, decisions} ->
      if source["locked"] do
        {[source | accepted], decisions}
      else
        free =
          for offer <- plan["candidate_activities"],
              offer["type"] == source["type"],
              offer["starts_at_s"] >= 0 and offer["starts_at_s"] < 1000,
              Enum.all?(accepted, fn a ->
                offer["id"] != a["id"] and
                  (offer["starts_at_s"] >= a["ends_at_s"] or
                     offer["ends_at_s"] <= a["starts_at_s"])
              end),
              do: offer

        unique = Enum.filter(free, fn row -> Enum.count(free, &(&1["id"] == row["id"])) == 1 end)
        ranks = tournament(source, unique)

        accepted =
          case ranks do
            %{1 => {id, _, _}} -> [Enum.find(unique, &(&1["id"] == id)) | accepted]
            _ -> accepted
          end

        {accepted, Map.put(decisions, source["id"], ranks)}
      end
    end)
  end

  for kind <- ~w(observe downlink) do
    test "chronological #{kind} choices preserve held work and exhaust eligible offers" do
      kind = unquote(kind)

      activity = fn id, start ->
        if kind == "observe",
          do: observe(id, "leo_1", "target", start, start + 10, 10.0),
          else: downlink(id, start, start + 10)
      end

      held = Map.put(activity.("held", 10), "locked", true)
      failures = [activity.("third", 300), activity.("second", 200), activity.("first", 100)]

      offers =
        for {id, start} <- [
              {"z", 400},
              {"a", 400},
              {"free", 10},
              {"free", 500},
              {"dup", 600},
              {"dup", 700},
              {"deadline", 1000}
            ],
            do: activity.(id, start)

      plan = %{"activities" => failures ++ [held], "candidate_activities" => offers}
      status = if kind == "observe", do: "failed", else: "missed"
      realized = Enum.map(failures, &%{id: &1["id"], status: status})
      artifact = repair(plan, current_epoch_s: 0, realized_state: %{activities: realized})
      {accepted, decisions} = replay(plan)
      assert Enum.map(accepted, & &1["id"]) == ["free", "a", "held"]
      assert Enum.map(artifact["activities"], & &1["id"]) == ["held", "a", "free"]
      assert Map.take(hd(artifact["activities"]), Map.keys(held)) == held

      for row <- tl(artifact["activities"]) do
        repair = row["repair"]
        expected = Map.fetch!(decisions, repair["source_activity_id"])
        ranking = repair["replacement_ranking"]
        assert ranking["selected_candidate_id"] == row["id"]
        assert length(ranking["rows"]) == map_size(expected)

        for {actual, index} <- Enum.with_index(ranking["rows"], 1) do
          assert actual["rank"] == index
          assert actual["selected"] == (index == 1)

          assert {actual["candidate_id"], actual["ranking_score"], actual["schedule_churn_s"]} ==
                   expected[index]
        end
      end

      assert decisions["third"] == %{}
      cancel = Enum.find(artifact["deltas"], &(&1["activity_id"] == "third"))
      assert cancel["repair_action"] == "canceled"

      assert cancel["reason"] ==
               if(kind == "observe",
                 do: "failed_observation_no_viable_replacement_window",
                 else: "missed_contact_no_viable_later_access_window"
               )

      assert Enum.any?(artifact["warnings"], &String.contains?(&1, "third"))

      assert Enum.any?(
               artifact["approval_requirements"],
               &(&1["action"] == "cancel" and &1["activity_id"] == "third")
             )
    end
  end
end
