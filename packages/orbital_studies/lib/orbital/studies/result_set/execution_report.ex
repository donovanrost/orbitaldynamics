defmodule Orbital.Studies.ResultSet.ExecutionReport do
  @moduledoc """
  Model limits and resumability classification for study execution reports.

  An execution report summarizes one study run: a fresh run, a failed-scenario
  retry batch, or a local checkpoint resume. Each kind declares its own model
  limits.
  """

  @doc """
  Returns the declared model limits for execution summary reports.
  """
  def execution_report_model_limits do
    [
      "artifact_level_execution_summary",
      "not_resumable",
      "no_persistent_queue",
      "failed_scenarios_are_reported_not_retried"
    ]
  end

  @doc """
  Returns the declared model limits for an explicit failed-scenario retry batch.
  """
  def retry_execution_report_model_limits do
    [
      "artifact_level_execution_summary",
      "failed_scenario_retry_batch",
      "no_checkpoint_resume",
      "no_persistent_queue",
      "source_results_are_not_merged",
      "failed_scenarios_are_not_automatically_retried"
    ]
  end

  @doc """
  Returns the declared model limits for local between-scenario checkpoint recovery.
  """
  def checkpoint_execution_report_model_limits do
    [
      "artifact_level_execution_summary",
      "local_checkpoint_resume",
      "completed_scenario_outcomes_are_integrity_checked_and_reused",
      "no_within_scenario_checkpoint",
      "no_distributed_recovery",
      "no_batch_recovery",
      "no_persistent_queue",
      "failed_scenarios_are_not_automatically_retried"
    ]
  end

  @doc """
  Returns the exact execution-report model limits for a report or run metadata map.
  """
  def execution_report_model_limits(report_or_run_metadata) when is_map(report_or_run_metadata) do
    cond do
      local_checkpoint_resume?(report_or_run_metadata) ->
        checkpoint_execution_report_model_limits()

      failed_scenario_retry?(report_or_run_metadata) ->
        retry_execution_report_model_limits()

      true ->
        execution_report_model_limits()
    end
  end

  @doc """
  Returns every execution-report model-limit value accepted by JSON Schema.
  """
  def execution_report_model_limit_values do
    Enum.uniq(
      execution_report_model_limits() ++
        retry_execution_report_model_limits() ++ checkpoint_execution_report_model_limits()
    )
  end

  @doc "True when the run resumed from a local checkpoint."
  def local_checkpoint_resume?(report_or_run_metadata) do
    execution_resumability(report_or_run_metadata) == "local_checkpoint_resume"
  end

  @doc "True when the run retried previously failed scenarios."
  def failed_scenario_retry?(report_or_run_metadata) do
    execution_resumability(report_or_run_metadata) == "failed_scenario_retry"
  end

  defp execution_resumability(report_or_run_metadata) do
    execution_plan =
      Map.get(report_or_run_metadata, "execution_plan") ||
        Map.get(report_or_run_metadata, :execution_plan) || %{}

    Map.get(execution_plan, "resumability") || Map.get(execution_plan, :resumability)
  end
end
