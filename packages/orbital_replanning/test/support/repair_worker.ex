defmodule Orbital.Replanning.RepairWorker do
  @moduledoc false
  import Orbital.Campaign.Planner.TestSupport

  def identity do
    library = :orbital_replanning |> :code.priv_dir() |> Path.join("repair.so") |> File.read!()

    {:erlang.md5(library), Orbital.Replanning.RepairScoreTerms.module_info(:md5),
     Orbital.Replanning.RepairReplacementSelection.module_info(:md5),
     Orbital.Replanning.StrategyWorker.identity()}
  end

  defp offer(id, start_s, stop_s) do
    refreshed_downlink(id, start_s, stop_s)
    |> Map.put("source_window_id", "window:" <> id)
    |> put_in(["source_window", "id"], "window:" <> id)
  end

  def report(:repair) do
    source = offer("source", 100.0, 160.0)

    held =
      offer("held", 400.0, 460.0)
      |> Map.put("metadata", %{"locked" => true, "approval_status" => "approved"})

    repair(
      %{
        "activities" => [source, held],
        "candidate_activities" => [
          source,
          offer("z", 700.0, 760.0),
          offer("a", 700.0, 760.0)
        ]
      },
      current_epoch_s: 165.0,
      generated_at: ~U[2026-05-14 00:00:00Z],
      realized_state: %{
        activities: [%{id: "source", status: "missed", reason: "grant withdrawn"}]
      }
    )
  end

  def report(:partial), do: grant(730.0)
  def report(:strategy), do: compare(1.0)

  def grant(stop) do
    summary = %{
      "schema_contract" => "resource_summary.v1",
      "spacecraft_id" => "leo_1",
      "storage_capacity_mb" => 1000.0,
      "storage_used_mb" => 250.0,
      "downlink_capacity_mb" => 500.0,
      "payload_available" => true,
      "antenna_available" => true
    }

    candidates =
      for {id, index} <- [{"z", 1}, {"a", 2}] do
        window = "window:leo_1:ground_station_access:equator_prime:#{index}"

        refreshed_downlink(id, 700.0, stop)
        |> Map.put("source_window_id", window)
        |> put_in(["source_window", "id"], window)
      end

    repair(%{"activities" => [downlink("source", 100.0, 160.0)]},
      current_epoch_s: 165.0,
      generated_at: ~U[2026-05-14 00:00:00Z],
      realized_state: %{activities: [%{id: "source", status: "missed"}]},
      candidate_refresh: resource_refresh(candidates, resource_summaries: [summary]),
      mission_state:
        mission_state([%{"type" => "downlink_completion", "required_downlink_mb" => 60.0}]),
      ground_network: [
        %{
          id: "reduced",
          ground_station_id: "equator_prime",
          status: "available",
          capacity_fraction: 0.5,
          starts_at_s: 700.0,
          ends_at_s: stop
        }
      ]
    )
  end

  def compare(weight) do
    source = downlink("source", 100.0, 160.0)
    replacement = downlink("later", 700.0, 760.0) |> Map.put("score", 60.0)
    plan = base_plan(%{"activities" => [source], "candidate_activities" => [source, replacement]})

    strategy(plan,
      current_epoch_s: 0.0,
      mission_state: mission_state([]),
      approval_policy: %{blocked_risk_types: [], operator_review_risk_limit: 10},
      strategy_policy: %{
        schedule_stability_weight: weight,
        risk_weight: 0.0,
        approval_load_weight: 0.0
      },
      branches: [
        %{id: "baseline"},
        %{
          id: "outage",
          events: [
            %{
              type: "ground_station_outage",
              ground_station_id: "equator_prime",
              starts_at_s: 90.0,
              ends_at_s: 200.0
            }
          ]
        }
      ]
    )
  end

  def hold(kind) do
    artifact = report(kind)
    Process.register(self(), :pending_repair)

    receive do
      :publish -> artifact
    end
  end
end
