defmodule Contested.Repair do
  @moduledoc false
  import Orbital.Campaign.Planner.TestSupport
  alias Orbital.Replanning
  @now ~U[2026-05-14 00:00:00Z]

  def provider(start, stop, fraction) do
    %{
      provider_id: "test_station",
      entries:
        if(stop > start,
          do: [
            %{
              id: "grant",
              ground_station_id: "equator_prime",
              starts_at_s: start,
              ends_at_s: stop,
              capacity_fraction: fraction,
              availability: "reduced_capacity"
            }
          ],
          else: []
        )
    }
  end

  defp window(row, type, key, index) do
    id = "window:leo_1:#{type}:#{key}:#{index}"
    Map.merge(row, %{"source_window_id" => id, "source_window" => %{"id" => id, "type" => type}})
  end

  defp diff(offers, source) do
    fields = ~w(id type scenario_id starts_at_s ends_at_s)
    changes = ["starts_at_s_changed", "ends_at_s_changed"]

    new =
      for offer <- offers do
        row = Map.take(offer, fields)

        if row["id"] == "a" do
          Map.merge(row, %{
            "diff_reason" => "semantically_similar_prior_candidate_changed",
            "matched_prior_candidate_id" => "old",
            "semantic_change_reasons" => changes
          })
        else
          Map.put(row, "diff_reason", "not_present_in_prior_candidate_set")
        end
      end

    old =
      Map.merge(Map.take(source, fields), %{
        "invalidated_reason" => "replaced_by_semantically_similar_candidate",
        "replacement_candidate_id" => "a",
        "semantic_change_reasons" => changes
      })

    %{
      "schema_contract" => "candidate_diff_report.v1",
      "model" => "candidate_id_set_diff_with_semantic_change_reasons",
      "prior_candidate_count" => 1,
      "refreshed_candidate_count" => length(new),
      "retained_candidate_count" => 0,
      "new_candidate_count" => length(new),
      "invalidated_candidate_count" => 1,
      "retained_candidates" => [],
      "new_candidates" => new,
      "invalidated_candidates" => [old]
    }
  end

  def run(start, stop, image, store, [left, right, obs, dl, epoch], fraction) do
    [initial, capacity, request, _] = store

    held =
      observe("held", "leo_2", "protected", left, right, 5.0)
      |> Map.put("metadata", %{"locked" => true, "approval_status" => "approved"})

    old = downlink("old", dl, dl + 10)
    failed = observe("failed", "leo_1", "red", obs, obs + 10, 10.0)

    observations =
      for {id, index} <- [{"z", 1}, {"image", 2}, {"blocked", 3}] do
        observe(
          id,
          "leo_1",
          "red",
          if(id == "blocked", do: 70, else: image["start_s"]),
          if(id == "blocked", do: 80, else: image["end_s"]),
          10.0
        )
        |> window("target_visibility", "red", index)
        |> Map.merge(%{
          "score_terms" => %{"target_value" => 10.0},
          "scheduler_handoff" => %{
            "activity_type" => "observe",
            "external_id" => id,
            "schema_contract" => "planned_activity.v1"
          }
        })
      end

    offers =
      for {id, index, score} <- [{"high", 1, 500.0}, {"a", 2, 10.0}], stop > start do
        refreshed_downlink(id, start, stop)
        |> window("ground_station_access", "equator_prime", index)
        |> Map.merge(%{"score" => score, "score_terms" => %{"contact_value" => score}})
      end

    candidates = observations ++ offers

    summary = %{
      "schema_contract" => "resource_summary.v1",
      "spacecraft_id" => "leo_1",
      "storage_capacity_mb" => capacity,
      "storage_used_mb" => initial,
      "downlink_capacity_mb" => 500.0,
      "payload_available" => true,
      "antenna_available" => true
    }

    refresh =
      resource_refresh(candidates,
        refresh_id: "candidate_refresh:station:#{stop}",
        resource_summaries: [summary],
        candidate_diff_report: if(offers != [], do: diff(candidates, old))
      )

    refresh =
      Map.put(
        refresh,
        "invalidated_candidates",
        get_in(refresh, ["candidate_diff_report", "invalidated_candidates"]) || []
      )

    request = %{
      prior_plan:
        base_plan(%{"activities" => [old, failed, held], "candidate_activities" => [old]}),
      current_epoch_s: epoch,
      generated_at: @now,
      realized_state: %{
        activities: [%{id: "old", status: "missed"}, %{id: "failed", status: "failed"}]
      },
      candidate_refresh: refresh,
      mission_state:
        mission_state([%{"type" => "downlink_completion", "required_downlink_mb" => request}]),
      ground_network: provider(start, stop, fraction)
    }

    {Replanning.repair(request), candidates}
  end

  def strategy_request(activities, stop) do
    %{
      prior_plan:
        base_plan(%{
          "activities" => activities,
          "study_id" => "station_#{stop}",
          "plan_id" => "campaign_plan:station_#{stop}:2026-05-13T00:00:00Z"
        }),
      current_epoch_s: 65,
      remaining_horizon: %{"starts_at_s" => 65, "ends_at_s" => 1000},
      generated_at: @now,
      mission_state: mission_state([]),
      branches: [%{id: "baseline"}, %{id: "alpha"}],
      strategy_policy: %{
        mission_value_weight: 2.0,
        coverage_weight: 5.0,
        latency_weight: 0.25,
        downlink_completion_weight: 10.0,
        fuel_preservation_weight: 4.0,
        asset_balance_weight: 1.0,
        risk_weight: 1.0,
        approval_load_weight: 1.0
      }
    }
  end
end
