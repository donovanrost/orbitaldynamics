defmodule OrbitalDynamics.OrbitData.AcceptedStateContractTest do
  @moduledoc """
  Contract tests of the accepted-planning-state specs, in their producer package.

  * Real artifacts validate through the aggregate catalogue (`assert_valid_artifact/1`).
  * The spec validator agrees with the recorded outcomes of the hand-written validator it
    replaced (C2 equivalence harness, see `refactor/SPEC_GUIDE.md`). Tightening is allowed
    for mutations only; every real artifact must stay valid.
  """

  use ExUnit.Case, async: true

  import OrbitalDynamics.Artifact.TestHelpers

  alias OrbitalDynamics.Artifact.Spec.Equivalence
  alias OrbitalDynamics.Artifact.TestHelpers.InvalidArtifact

  alias OrbitalDynamics.OrbitData.{
    AcceptedPlanningStateSpec,
    ManeuverExecutionDeltaSpec,
    SpacecraftStateEstimateSpec
  }

  @fixtures Path.expand("../../fixtures/equivalence", __DIR__)
  @study_results Path.expand("../../fixtures/study_results", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]

  defp accepted_states,
    do:
      Equivalence.find_artifacts(
        @study_results,
        &Equivalence.matches?(&1, AcceptedPlanningStateSpec)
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
    assert {:error, %{"errors" => [_ | _]}} = validate_artifact(Map.put(state, "id", 7))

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
    test "#{name}: validator agrees with the recorded hand-written validator" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = artifacts(name)
      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()
      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"],
               "real artifact #{label} must stay valid: #{inspect(outcome["issues"])}"
      end
    end
  end
end
