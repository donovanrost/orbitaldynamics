defmodule Orbital.Replanning.Validation.TimelineHandoffFixtures do
  @moduledoc false

  alias Orbital.Evidence

  def timeline_diff_report_fixture_observations do
    "timeline_diff_report.v2"
    |> Evidence.artifact_observations(timeline_diff_report_fixture())
  end

  def timeline_diff_report_fixture do
    read_json!("study_results/timeline_diff_report_v2.json")
  end

  def timeline_feedback_report_fixture_observations do
    "timeline_feedback_report.v2"
    |> Evidence.artifact_observations(timeline_feedback_report_fixture())
  end

  def timeline_feedback_report_fixture do
    read_json!("study_results/timeline_feedback_report_v2.json")
  end

  def scheduler_handoff_manifest_fixture_observations do
    "scheduler_handoff_manifest.v2"
    |> Evidence.artifact_observations(scheduler_handoff_manifest_fixture())
  end

  def scheduler_handoff_manifest_fixture do
    read_json!("study_results/scheduler_handoff_manifest_v2.json")
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
