defmodule Orbital.Studies.ResultSet.ExecutionReport do
  @moduledoc """
  Scenario accounting, model limits and resumability classification for study execution reports.

  An execution report summarizes one study run: a fresh run, a failed-scenario
  retry batch, or a local checkpoint resume. Each kind declares its own model
  limits.
  """

  @doc """
  Returns completed propagation rows and each first error paired with its placement row.

  A propagated scenario can still fail during event detection. Preserve error
  order for retry validation and count only scenarios with positive evidence.
  """
  def scenario_outcomes(result_set) do
    propagated = result_set.omitted_trajectories ++ result_set.trajectory_results
    errors = result_set.errors
    identity = scenario_identity(propagated, errors)
    placements = Map.new(propagated, &{identity.(&1), &1})

    {failed, completed} =
      errors
      |> Enum.uniq_by(identity)
      |> Enum.map_reduce(placements, fn error, remaining ->
        {placement, remaining} = Map.pop(remaining, identity.(error), error)
        {{error, placement}, remaining}
      end)

    {Map.values(completed), failed}
  end

  # Runner always supplies indexes. For manual sets, join an unindexed row
  # to an indexed one only when the id identifies a single source index.
  defp scenario_identity(propagated, errors) do
    if Enum.all?(propagated, &indexed?/1) and Enum.all?(errors, &indexed?/1) do
      &identity/1
    else
      indexes =
        (propagated ++ errors)
        |> Enum.filter(&indexed?/1)
        |> Enum.group_by(&scenario_id/1, &scenario_index/1)
        |> Map.new(fn {id, values} ->
          case Enum.uniq(values) do
            [index] -> {id, index}
            _ -> {id, nil}
          end
        end)

      fn row ->
        {index, id} = identity(row)
        {index || Map.get(indexes, id), id}
      end
    end
  end

  defp indexed?(row), do: is_integer(scenario_index(row))
  defp identity(row), do: {scenario_index(row), scenario_id(row)}
  defp scenario_index(row), do: Map.get(row, :scenario_index, row["scenario_index"])

  defp scenario_id(row),
    do: Orbital.Artifact.Identifier.encode(Map.get(row, :scenario_id, row["scenario_id"]))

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
