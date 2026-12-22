defmodule Orbital.OrbitData.AcceptedStateContract do
  @moduledoc """
  Executable contracts for accepted planning states and their row artifacts.

  `Orbital.OrbitData` produces `accepted_planning_state.v1` artifacts and
  validates them against this module directly. The contracts are specs, see
  `Orbital.OrbitData.AcceptedPlanningStateSpec`.
  """

  use Orbital.Artifact.Spec.Group,
    specs: [
      Orbital.OrbitData.AcceptedPlanningStateSpec,
      Orbital.OrbitData.SpacecraftStateEstimateSpec,
      Orbital.OrbitData.ManeuverExecutionDeltaSpec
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
        "identity_fields" => [
          "spacecraft_id",
          "scenario_id",
          "epoch.seconds",
          "epoch.femtoseconds",
          "epoch.scale"
        ],
        "ordering" => [
          "spacecraft_id",
          "scenario_id",
          "epoch.seconds",
          "epoch.femtoseconds",
          "epoch.scale"
        ]
      }
    ]
  end
end
