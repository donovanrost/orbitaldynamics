defmodule OrbitalDynamics.CampaignPlanner.SchedulerHandoffPressureBranches do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    SchedulerHandoffDirectPressureBranches,
    SchedulerHandoffSourceReports,
    OperatorReviewPressureBranches
  }

  def from_prior_plan(prior_plan, policy) do
    prior_plan
    |> SchedulerHandoffSourceReports.prior_plan_scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.pressure_rows_with_source()
    |> from_rows(policy)
  end

  def from_mission_state(mission_state, policy) do
    mission_state
    |> SchedulerHandoffSourceReports.scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.pressure_rows_with_source()
    |> from_rows(policy)
  end

  defp from_rows(rows, policy) do
    Enum.flat_map(rows, fn {row, source_prefix, index} ->
      from_row(row, index, policy, source_prefix)
    end)
  end

  defp from_row(row, index, policy, source_prefix) do
    source_review_row =
      case Map.get(row, "source_review_row") do
        %{} = source ->
          source
          |> Encoding.stringify_keys()
          |> Map.put_new("approval_status", row["approval_status"])
          |> SchedulerHandoffSourceReports.Rows.put_source_report_trust_boundary(row)

        _source ->
          %{}
      end

    source_review_branches =
      if source_review_row == %{} do
        []
      else
        OperatorReviewPressureBranches.from_row(
          source_review_row,
          index,
          policy,
          "#{source_prefix}.source_review_row"
        )
      end

    if source_review_branches != [] do
      source_review_branches
    else
      SchedulerHandoffDirectPressureBranches.branches(
        row,
        source_review_row,
        index,
        policy,
        source_prefix
      )
    end
  end
end
