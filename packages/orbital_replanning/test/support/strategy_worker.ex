defmodule Orbital.Replanning.StrategyWorker do
  @moduledoc false
  alias Orbital.Campaign.Planner.{StrategicScoreTerms, TestSupport}
  alias Orbital.Replanning

  def identity do
    modules =
      for module <- [
            StrategicScoreTerms,
            StrategicScoreTerms.Native,
            Replanning.StrategyBranchEvaluation,
            Replanning.StrategyOrchestration
          ],
          do: module.module_info(:md5)

    library = :orbital_campaign |> :code.priv_dir() |> Path.join("strategy.so") |> File.read!()
    {modules, :erlang.md5(library), System.otp_release(), System.version()}
  end

  def report(score) do
    plan =
      TestSupport.base_plan(%{
        "activities" => [
          TestSupport.observe("o", "leo_1", "target", 100.0, 160.0, score),
          TestSupport.downlink("d", 180.0, 240.0)
        ]
      })

    TestSupport.strategy(plan,
      current_epoch_s: 0.0,
      mission_state: TestSupport.mission_state([]),
      branches: [
        %{id: "baseline"},
        %{id: "alpha"},
        %{id: "fuel", events: [%{type: "fuel_preservation_mode"}]}
      ]
    )
  end

  def hold(score) do
    result = report(score)
    Process.register(self(), :pending_strategy)

    receive do
      :publish -> result
    end
  end
end
