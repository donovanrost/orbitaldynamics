defmodule OrbitalDynamics.MissionAnalysis.PlanValidation.CommandLimitsParityTest do
  use ExUnit.Case, async: true
  alias OrbitalDynamics.MissionAnalysis.CommandLimits, as: Engine
  alias OrbitalDynamics.MissionAnalysis.PlanValidation.CommandLimits, as: Checker

  # The independent checker keeps its own copy of the engine's command-input limits.
  test "the checker's command limits equal the engine's" do
    for limit <- [:max_contacts, :max_calendar, :max_requirements] do
      assert apply(Checker, limit, []) == apply(Engine, limit, [])
    end
  end
end
