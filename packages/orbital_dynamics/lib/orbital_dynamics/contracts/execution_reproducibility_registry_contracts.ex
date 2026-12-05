defmodule OrbitalDynamics.Contracts.ExecutionReproducibilityRegistryContracts do
  @moduledoc false

  @behaviour Orbital.Artifact.Contract

  alias OrbitalDynamics.Contracts.ExecutionReproducibilityValidation

  @impl true
  def contracts do
    %{
      "execution_report.v1" => %{
        "schema_contract" => "execution_report.v1",
        "artifact_family" => "execution_report",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "study_id",
          "status",
          "execution_mode",
          "scenario_count",
          "completed_scenario_count",
          "failed_scenario_count",
          "event_result_count",
          "failed_scenarios",
          "assumptions"
        ],
        "optional_fields" => [
          "run_id",
          "backend",
          "node",
          "model_limits",
          "batch_propagation",
          "task_chunk_size",
          "timeout",
          "effective_task_concurrency",
          "task_supervisor_node",
          "task_supervisor_nodes",
          "execution_plan",
          "phase_timings_ms",
          "node_distribution"
        ],
        "nested_contracts" => []
      }
    }
  end

  @impl true
  def validate_contract("execution_report.v1", _contract, artifact) do
    ExecutionReproducibilityValidation.validate([], "$", artifact, "execution_report.v1")
  end
end
