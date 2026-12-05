defmodule Orbital.MissionAnalysis.Scheduling.Greedy do
  @moduledoc "Value-first greedy baseline; the controller supplies its canonical initial order."
  @behaviour Orbital.MissionAnalysis.Scheduling.Strategy

  @impl Orbital.MissionAnalysis.Scheduling.Strategy
  def id, do: "mission_analysis.scheduling.greedy"
  @impl true
  def propose(_, _, _, _), do: :done
end
