defmodule Orbital.Replanning.Validation.ResourcePressureHandoffFixtures do
  alias Orbital.Evidence

  import Orbital.Replanning.Validation.CandidateRefreshReadinessReplayFixtures,
    only: [
      operational_readiness_resource_pressure_fixture: 0,
      quality_gate_resource_pressure_fixture: 0
    ]

  def scheduler_handoff_resource_pressure_fixture_observations do
    "scheduler_handoff_manifest.v2"
    |> Evidence.artifact_observations(scheduler_handoff_resource_pressure_fixture())
  end

  def scheduler_handoff_resource_pressure_fixture do
    read_json!("study_results/scheduler_handoff_resource_pressure_v1.json")
  end

  def operator_review_resource_pressure_fixture_observations do
    "operator_review_package.v2"
    |> Evidence.artifact_observations(operator_review_resource_pressure_fixture())
  end

  def operator_review_resource_pressure_fixture do
    read_json!("study_results/operator_review_resource_pressure_v1.json")
  end

  def operational_readiness_resource_pressure_fixture_observations do
    "operational_readiness_report.v2"
    |> Evidence.artifact_observations(operational_readiness_resource_pressure_fixture())
  end

  def quality_gate_resource_pressure_fixture_observations do
    "quality_gate_report.v2"
    |> Evidence.artifact_observations(quality_gate_resource_pressure_fixture())
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
