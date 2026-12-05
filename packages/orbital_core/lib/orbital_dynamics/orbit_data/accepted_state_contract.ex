defmodule OrbitalDynamics.OrbitData.AcceptedStateContract do
  @moduledoc """
  Executable contracts for accepted planning states and their row artifacts.

  `OrbitalDynamics.OrbitData` produces `accepted_planning_state.v1` artifacts and
  validates them against this module directly.
  """

  @behaviour OrbitalDynamics.Artifact.Contract

  import OrbitalDynamics.Artifact.PrimitiveValidation, only: [require_fields: 4]

  alias OrbitalDynamics.OrbitData.AcceptedStateContractChecks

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

  @impl true
  def contracts do
    %{
      "accepted_planning_state.v1" => %{
        "schema_contract" => "accepted_planning_state.v1",
        "artifact_family" => "accepted_planning_state",
        "schema_version" => 1,
        "required_fields" => [
          "schema_version",
          "artifact_type",
          "snapshot_id",
          "accepted_at",
          "spacecraft_states",
          "source",
          "quality",
          "provenance"
        ],
        "optional_fields" => ["maneuver_execution_deltas"],
        "nested_contracts" => ["spacecraft_state_estimate.v1", "maneuver_execution_delta.v1"]
      },
      "spacecraft_state_estimate.v1" => %{
        "schema_contract" => "spacecraft_state_estimate.v1",
        "artifact_family" => "spacecraft_state_estimate",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "spacecraft_id",
          "scenario_id",
          "epoch",
          "frame",
          "state_vector",
          "source",
          "quality"
        ],
        "optional_fields" => ["trust_boundary", "provenance", "metadata"],
        "nested_contracts" => []
      },
      "maneuver_execution_delta.v1" => %{
        "schema_contract" => "maneuver_execution_delta.v1",
        "artifact_family" => "maneuver_execution_delta",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "activity_id",
          "status",
          "source",
          "quality"
        ],
        "optional_fields" => [
          "epoch_s",
          "delta_v_km_s",
          "trust_boundary",
          "provenance",
          "metadata"
        ],
        "nested_contracts" => []
      }
    }
  end

  @impl true
  def validate_contract("accepted_planning_state.v1", contract, artifact) do
    AcceptedStateContractChecks.validate_planning_state(
      [],
      "$",
      artifact,
      contract["required_fields"]
    )
  end

  def validate_contract("spacecraft_state_estimate.v1", contract, artifact) do
    []
    |> require_fields("$", artifact, contract["required_fields"])
    |> AcceptedStateContractChecks.validate_spacecraft_state_estimate("$", artifact)
  end

  def validate_contract("maneuver_execution_delta.v1", contract, artifact) do
    []
    |> require_fields("$", artifact, contract["required_fields"])
    |> AcceptedStateContractChecks.validate_maneuver_execution_delta("$", artifact)
  end
end
