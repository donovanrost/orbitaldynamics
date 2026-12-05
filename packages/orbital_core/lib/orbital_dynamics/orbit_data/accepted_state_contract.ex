defmodule OrbitalDynamics.OrbitData.AcceptedStateContract do
  @moduledoc """
  Executable contracts for accepted planning states and their row artifacts.

  `OrbitalDynamics.OrbitData` produces `accepted_planning_state.v1` artifacts and
  validates them against this module directly. The contracts are specs, see
  `OrbitalDynamics.OrbitData.AcceptedPlanningStateSpec`.
  """

  use OrbitalDynamics.Artifact.Spec.Group,
    specs: [
      OrbitalDynamics.OrbitData.AcceptedPlanningStateSpec,
      OrbitalDynamics.OrbitData.SpacecraftStateEstimateSpec,
      OrbitalDynamics.OrbitData.ManeuverExecutionDeltaSpec
    ]

  @doc """
  Generated-identifier scopes of `accepted_planning_state.v1`, published in the schema
  identity policy.
  """
  @spec generated_id_scopes() :: [map()]
  def generated_id_scopes do
    [
      %{
        "scope" => "accepted_planning_state.v1.spacecraft_states",
        "identity_fields" => ["spacecraft_id", "scenario_id", "epoch.seconds_since_j2000"],
        "ordering" => ["spacecraft_id", "scenario_id", "epoch.seconds_since_j2000"]
      }
    ]
  end
end
