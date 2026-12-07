defmodule Orbital.Resources.Validation.ResourceProjectionFixtures do
  @moduledoc false

  alias Orbital.Evidence

  def resource_projection_report_fixture_observations do
    "resource_projection_report.v2"
    |> Evidence.artifact_observations(resource_projection_report_fixture())
  end

  def resource_projection_report_fixture do
    read_json!("study_results/resource_projection_report_v2.json")
  end

  def resource_projection_flow_summary_fixture_observations do
    "resource_projection_flow_summary.v2"
    |> Evidence.artifact_observations(resource_projection_flow_summary_fixture())
  end

  def resource_projection_flow_summary_fixture do
    read_json!("study_results/resource_projection_flow_summary_v2.json")
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
