defmodule Orbital.Replanning.RepairWorker do
  @moduledoc false
  import Orbital.Campaign.Planner.TestSupport

  def identity do
    library = :orbital_replanning |> :code.priv_dir() |> Path.join("repair.so") |> File.read!()

    {:erlang.md5(library), Orbital.Replanning.RepairScoreTerms.module_info(:md5),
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

  def report(:strategy), do: compare(1.0)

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
