defmodule Orbital.OrbitData.AcceptedStateContractTest do
  @moduledoc """
  Contract tests of the accepted-planning-state specs, in their producer package.

  * Real artifacts validate through the aggregate catalogue (`assert_valid_artifact/1`).
  * Every single-field breakage of a real artifact is rejected
    (`Orbital.Artifact.Spec.Mutations`).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations
  alias Orbital.Artifact.TestHelpers.InvalidArtifact

  alias Orbital.OrbitData.{
    AcceptedPlanningStateSpec,
    ManeuverExecutionDeltaSpec,
    SpacecraftStateEstimateSpec
  }

  @study_results Path.expand("../../fixtures/study_results", __DIR__)

  defp accepted_states,
    do:
      Mutations.find_artifacts(
        @study_results,
        &Mutations.matches?(&1, AcceptedPlanningStateSpec)
      )

  defp rows(field, contract),
    do:
      for(
        a <- accepted_states(),
        row <- Map.get(a, field, []),
        do: Map.put(row, "schema_contract", contract)
      )

  test "accepted states and their rows are valid" do
    # Some fixtures in study_results are deliberately malformed (migration reports).
    states = Enum.filter(accepted_states(), &Map.has_key?(&1, "snapshot_id"))
    assert states != []

    for state <- states do
      assert_valid_artifact(state, contract: "accepted_planning_state.v1")
    end

    for row <- rows("spacecraft_states", "spacecraft_state_estimate.v1"),
        do: assert_valid_artifact(row)
  end

  test "a broken accepted state is invalid, without raising" do
    [state | _] = accepted_states()
    refute valid_artifact?(Map.delete(state, "spacecraft_states"))
    assert {:error, %{"errors" => [_ | _]}} = validate_artifact(Map.put(state, "snapshot_id", 7))

    assert_raise InvalidArtifact, fn ->
      assert_valid_artifact(%{"schema_contract" => "nope.v1"})
    end
  end

  defp artifacts("accepted_planning_state.v1"), do: accepted_states()

  defp artifacts("spacecraft_state_estimate.v1"),
    do: rows("spacecraft_states", "spacecraft_state_estimate.v1")

  defp artifacts("maneuver_execution_delta.v1"),
    do: rows("maneuver_execution_deltas", "maneuver_execution_delta.v1")

  for {name, spec} <- [
        {"accepted_planning_state.v1", AcceptedPlanningStateSpec},
        {"spacecraft_state_estimate.v1", SpacecraftStateEstimateSpec},
        {"maneuver_execution_delta.v1", ManeuverExecutionDeltaSpec}
      ] do
    test "#{name}: every single-field breakage of a real artifact is rejected" do
      spec = unquote(spec)
      result = Mutations.check(spec, artifacts(unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
