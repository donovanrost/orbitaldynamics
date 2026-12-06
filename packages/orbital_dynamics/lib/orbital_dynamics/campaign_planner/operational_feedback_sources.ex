defmodule OrbitalDynamics.CampaignPlanner.OperationalFeedbackSources do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  alias OrbitalDynamics.CampaignPlanner.{
    ActivitySourceMetadata,
    ActivitySourceRows,
    BranchRefreshSourceInputs,
    SchedulerHandoffSourceReports,
    CommandWindowOperationalFeedback,
    ManeuverReviewFeedbackRows,
    ManeuverReviewOperationalFeedback,
    ManeuverReviewResultArtifactRows,
    OperationalTimelineSourceRows,
    OperatorReviewOperationalFeedback,
    OperatorReviewSourceReports,
    RealizedActivitiesOperationalFeedback,
    ReviewSourceReports
  }

  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization

  def source_rows(rows) do
    Enum.reduce(rows, Normalization.normalize(%{}), fn row, merged ->
      feedback = Map.get(row, "source_operational_feedback", %{})
      Normalization.merge(merged, feedback)
    end)
  end

  def prior_plan_timeline_feedback_operational_feedback(prior_plan) do
    prior_plan
    |> ReviewSourceReports.prior_plan_timeline_feedback_reports()
    |> Enum.reduce(Normalization.normalize(%{}), fn {_source_path, report}, feedback ->
      report
      |> Map.get("operational_feedback", %{})
      |> Normalization.merge(feedback)
    end)
  end

  def mission_state_timeline_feedback_operational_feedback(mission_state) do
    mission_state
    |> ReviewSourceReports.timeline_feedback_reports()
    |> Enum.reduce(Normalization.normalize(%{}), fn {_source_path, report}, feedback ->
      report
      |> Map.get("operational_feedback", %{})
      |> Normalization.merge(feedback)
    end)
  end

  def prior_plan_planned_activity_operational_feedback(prior_plan) do
    prior_plan
    |> ActivitySourceRows.prior_plan_planned_activity_rows()
    |> operational_timeline_rows_operational_feedback()
  end

  def mission_state_planned_activity_operational_feedback(mission_state) do
    mission_state
    |> ActivitySourceRows.mission_state_planned_activity_rows()
    |> operational_timeline_rows_operational_feedback()
  end

  def prior_plan_proposed_contact_operational_feedback(prior_plan) do
    prior_plan
    |> ActivitySourceRows.prior_plan_proposed_contact_rows()
    |> operational_timeline_rows_operational_feedback()
  end

  def mission_state_proposed_contact_operational_feedback(mission_state) do
    mission_state
    |> ActivitySourceRows.mission_state_proposed_contact_rows()
    |> operational_timeline_rows_operational_feedback()
  end

  def prior_plan_realized_activity_operational_feedback(prior_plan) do
    prior_plan
    |> ActivitySourceRows.prior_plan_realized_activity_rows()
    |> then(fn rows ->
      RealizedActivitiesOperationalFeedback.feedback(%{"realized_activities" => rows}, prior_plan)
    end)
  end

  def mission_state_realized_activity_operational_feedback(mission_state, prior_plan) do
    mission_state
    |> ActivitySourceRows.mission_state_realized_activity_rows(prior_plan)
    |> then(fn rows ->
      RealizedActivitiesOperationalFeedback.feedback(%{"realized_activities" => rows}, prior_plan)
    end)
  end

  def prior_plan_operational_timeline_operational_feedback(prior_plan) do
    prior_plan
    |> ReviewSourceReports.prior_plan_operational_timeline_reports()
    |> OperationalTimelineSourceRows.rows()
    |> operational_timeline_rows_operational_feedback()
  end

  def mission_state_operational_timeline_operational_feedback(mission_state) do
    mission_state
    |> ReviewSourceReports.operational_timeline_reports()
    |> OperationalTimelineSourceRows.rows()
    |> operational_timeline_rows_operational_feedback()
  end

  def prior_plan_command_window_operational_feedback(prior_plan) do
    prior_plan
    |> ReviewSourceReports.prior_plan_command_window_reports()
    |> CommandWindowOperationalFeedback.from_reports()
  end

  def mission_state_command_window_operational_feedback(mission_state) do
    mission_state
    |> ReviewSourceReports.command_window_reports()
    |> CommandWindowOperationalFeedback.from_reports()
  end

  def prior_plan_maneuver_review_operational_feedback(prior_plan) do
    ManeuverReviewOperationalFeedback.prior_plan_source_rows(
      prior_plan_maneuver_review_report_rows(prior_plan),
      prior_plan_result_artifact_maneuver_review_rows(prior_plan)
    )
    |> ManeuverReviewOperationalFeedback.from_rows()
  end

  def mission_state_maneuver_review_operational_feedback(mission_state) do
    mission_state
    |> ReviewSourceReports.maneuver_review_reports()
    |> ManeuverReviewOperationalFeedback.mission_state_source_rows()
    |> ManeuverReviewOperationalFeedback.from_rows()
  end

  def prior_plan_operator_review_source_operational_feedback(prior_plan) do
    prior_plan
    |> OperatorReviewSourceReports.prior_plan_operator_review_packages()
    |> OperatorReviewSourceReports.operational_feedback_rows()
    |> source_rows()
  end

  def mission_state_operator_review_source_operational_feedback(mission_state) do
    mission_state
    |> OperatorReviewSourceReports.operator_review_packages()
    |> OperatorReviewSourceReports.operational_feedback_rows()
    |> source_rows()
  end

  def prior_plan_operator_review_operational_feedback(prior_plan) do
    prior_plan
    |> OperatorReviewSourceReports.prior_plan_operator_review_packages()
    |> OperatorReviewSourceReports.rows()
    |> operator_review_rows_operational_feedback()
  end

  def mission_state_operator_review_operational_feedback(mission_state) do
    mission_state
    |> OperatorReviewSourceReports.operator_review_packages()
    |> OperatorReviewSourceReports.rows()
    |> operator_review_rows_operational_feedback()
  end

  def prior_plan_scheduler_handoff_source_operational_feedback(prior_plan) do
    prior_plan
    |> SchedulerHandoffSourceReports.prior_plan_scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.operational_feedback_rows()
    |> source_rows()
  end

  def mission_state_scheduler_handoff_source_operational_feedback(mission_state) do
    mission_state
    |> SchedulerHandoffSourceReports.scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.operational_feedback_rows()
    |> source_rows()
  end

  def prior_plan_scheduler_handoff_operational_feedback(prior_plan) do
    prior_plan
    |> SchedulerHandoffSourceReports.prior_plan_scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.source_review_rows()
    |> operator_review_rows_operational_feedback()
  end

  def mission_state_scheduler_handoff_operational_feedback(mission_state) do
    mission_state
    |> SchedulerHandoffSourceReports.scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.source_review_rows()
    |> operator_review_rows_operational_feedback()
  end

  def mission_state_timeline_feedback_report(mission_state) do
    mission_state
    |> ReviewSourceReports.timeline_feedback_reports()
    |> case do
      [{_source_path, report}] ->
        report

      reports when is_list(reports) and reports != [] ->
        BranchRefreshSourceInputs.merge_reports(reports)

      _reports ->
        %{}
    end
  end

  def prior_plan_operational_timeline_source_metadata(prior_plan) do
    ReviewSourceReports.operational_timeline_source_metadata(
      ReviewSourceReports.prior_plan_operational_timeline_reports(prior_plan),
      prior_plan_operational_timeline_rows(prior_plan)
    )
  end

  def mission_state_operational_timeline_source_metadata(mission_state) do
    ReviewSourceReports.operational_timeline_source_metadata(
      ReviewSourceReports.operational_timeline_reports(mission_state),
      mission_state_operational_timeline_rows(mission_state)
    )
  end

  def prior_plan_planned_activity_source_metadata(prior_plan) do
    prior_plan
    |> ActivitySourceRows.prior_plan_planned_activity_rows_with_source()
    |> ActivitySourceMetadata.metadata("planned_activity.v2")
  end

  def mission_state_planned_activity_source_metadata(mission_state) do
    mission_state
    |> ActivitySourceRows.mission_state_planned_activity_rows_with_source()
    |> ActivitySourceMetadata.metadata("planned_activity.v2")
  end

  def prior_plan_proposed_contact_source_metadata(prior_plan) do
    prior_plan
    |> ActivitySourceRows.prior_plan_proposed_contact_rows_with_source()
    |> ActivitySourceMetadata.metadata("proposed_contact.v2")
  end

  def mission_state_proposed_contact_source_metadata(mission_state) do
    mission_state
    |> ActivitySourceRows.mission_state_proposed_contact_rows_with_source()
    |> ActivitySourceMetadata.metadata("proposed_contact.v2")
  end

  def prior_plan_realized_activity_source_metadata(prior_plan) do
    prior_plan
    |> ActivitySourceRows.prior_plan_realized_activity_rows_with_source()
    |> ActivitySourceMetadata.realized_metadata()
  end

  def mission_state_realized_activity_source_metadata(mission_state, prior_plan) do
    mission_state
    |> ActivitySourceRows.mission_state_realized_activity_rows_with_source(prior_plan)
    |> ActivitySourceMetadata.realized_metadata()
  end

  def prior_plan_command_window_source_metadata(prior_plan) do
    ReviewSourceReports.command_window_source_metadata(
      ReviewSourceReports.prior_plan_command_window_reports(prior_plan),
      prior_plan_command_window_rows(prior_plan)
    )
  end

  def mission_state_command_window_source_metadata(mission_state) do
    ReviewSourceReports.command_window_source_metadata(
      ReviewSourceReports.command_window_reports(mission_state),
      mission_state_command_window_rows(mission_state)
    )
  end

  def prior_plan_timeline_feedback_source_metadata(prior_plan) do
    prior_plan
    |> ReviewSourceReports.prior_plan_timeline_feedback_reports()
    |> ReviewSourceReports.timeline_feedback_source_metadata()
  end

  def mission_state_timeline_feedback_source_metadata(mission_state) do
    mission_state
    |> ReviewSourceReports.timeline_feedback_reports()
    |> ReviewSourceReports.timeline_feedback_source_metadata()
  end

  def prior_plan_maneuver_review_source_metadata(prior_plan) do
    source_rows = prior_plan_maneuver_review_source_rows(prior_plan)

    ReviewSourceReports.maneuver_review_source_metadata(
      ReviewSourceReports.prior_plan_maneuver_review_reports(prior_plan),
      Enum.filter(source_rows, &ManeuverReviewFeedbackRows.feedback_row?/1),
      source_rows,
      %{
        "source_result_artifact_count" => positive_count(prior_plan_result_artifacts(prior_plan)),
        "source_result_artifact_maneuver_review_row_count" =>
          positive_count(prior_plan_result_artifact_maneuver_review_rows(prior_plan))
      }
    )
  end

  defp positive_count([]), do: nil
  defp positive_count(rows), do: length(rows)

  def mission_state_maneuver_review_source_metadata(mission_state) do
    source_rows = mission_state_maneuver_review_source_rows(mission_state)

    ReviewSourceReports.maneuver_review_source_metadata(
      ReviewSourceReports.maneuver_review_reports(mission_state),
      Enum.filter(source_rows, &ManeuverReviewFeedbackRows.feedback_row?/1),
      source_rows,
      %{}
    )
  end

  def prior_plan_operator_review_source_metadata(prior_plan) do
    prior_plan
    |> OperatorReviewSourceReports.prior_plan_operator_review_packages()
    |> OperatorReviewSourceReports.source_metadata_from_packages("operator_review_package.v2")
  end

  def mission_state_operator_review_source_metadata(mission_state) do
    mission_state
    |> OperatorReviewSourceReports.operator_review_packages()
    |> OperatorReviewSourceReports.source_metadata_from_packages("operator_review_package.v2")
  end

  def prior_plan_operator_review_source_operational_feedback_metadata(prior_plan) do
    prior_plan
    |> OperatorReviewSourceReports.prior_plan_operator_review_packages()
    |> OperatorReviewSourceReports.source_operational_feedback_metadata()
  end

  def mission_state_operator_review_source_operational_feedback_metadata(mission_state) do
    mission_state
    |> OperatorReviewSourceReports.operator_review_packages()
    |> OperatorReviewSourceReports.source_operational_feedback_metadata()
  end

  def prior_plan_scheduler_handoff_source_review_metadata(prior_plan) do
    prior_plan
    |> SchedulerHandoffSourceReports.prior_plan_scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.source_review_metadata()
  end

  def mission_state_scheduler_handoff_source_review_metadata(mission_state) do
    mission_state
    |> SchedulerHandoffSourceReports.scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.source_review_metadata()
  end

  def prior_plan_scheduler_handoff_source_operational_feedback_metadata(prior_plan) do
    prior_plan
    |> SchedulerHandoffSourceReports.prior_plan_scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.source_operational_feedback_metadata()
  end

  def mission_state_scheduler_handoff_source_operational_feedback_metadata(mission_state) do
    mission_state
    |> SchedulerHandoffSourceReports.scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.source_operational_feedback_metadata()
  end

  def prior_plan_scheduler_handoff_all_operational_feedback_rows(prior_plan) do
    prior_plan
    |> SchedulerHandoffSourceReports.prior_plan_scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.all_operational_feedback_rows()
  end

  def mission_state_scheduler_handoff_all_operational_feedback_rows(mission_state) do
    mission_state
    |> SchedulerHandoffSourceReports.scheduler_handoff_manifests()
    |> SchedulerHandoffSourceReports.all_operational_feedback_rows()
  end

  def prior_plan_operator_review_all_operational_feedback_rows(prior_plan) do
    prior_plan
    |> OperatorReviewSourceReports.prior_plan_operator_review_packages()
    |> OperatorReviewSourceReports.all_operational_feedback_rows()
  end

  def mission_state_operator_review_all_operational_feedback_rows(mission_state) do
    mission_state
    |> OperatorReviewSourceReports.operator_review_packages()
    |> OperatorReviewSourceReports.all_operational_feedback_rows()
  end

  defp prior_plan_maneuver_review_report_rows(prior_plan) do
    prior_plan
    |> ReviewSourceReports.prior_plan_maneuver_review_direct_reports()
    |> Enum.flat_map(fn {_source_path, report} -> Map.get(report, "rows", []) end)
  end

  defp prior_plan_maneuver_review_source_rows(prior_plan) do
    ManeuverReviewOperationalFeedback.prior_plan_source_rows(
      prior_plan_maneuver_review_report_rows(prior_plan),
      prior_plan_result_artifact_maneuver_review_rows(prior_plan)
    )
  end

  defp mission_state_maneuver_review_source_rows(mission_state) do
    mission_state
    |> ReviewSourceReports.maneuver_review_reports()
    |> ManeuverReviewOperationalFeedback.mission_state_source_rows()
  end

  defp prior_plan_result_artifacts(prior_plan) do
    prior_plan
    |> SourceEntries.result_artifacts("prior_plan")
    |> Enum.map(fn {_source_path, artifact} -> artifact end)
  end

  defp prior_plan_result_artifact_maneuver_review_rows(prior_plan) do
    prior_plan
    |> SourceEntries.result_artifacts("prior_plan")
    |> Enum.flat_map(fn {source_path, artifact} ->
      ManeuverReviewResultArtifactRows.rows(artifact, source_path)
    end)
  end

  defp prior_plan_operational_timeline_rows(prior_plan) do
    prior_plan
    |> ReviewSourceReports.prior_plan_operational_timeline_reports()
    |> OperationalTimelineSourceRows.rows()
  end

  defp mission_state_operational_timeline_rows(mission_state) do
    mission_state
    |> ReviewSourceReports.operational_timeline_reports()
    |> OperationalTimelineSourceRows.rows()
  end

  defp prior_plan_command_window_rows(prior_plan) do
    prior_plan
    |> ReviewSourceReports.prior_plan_command_window_reports()
    |> CommandWindowOperationalFeedback.rows()
  end

  defp mission_state_command_window_rows(mission_state) do
    mission_state
    |> ReviewSourceReports.command_window_reports()
    |> CommandWindowOperationalFeedback.rows()
  end

  defp operator_review_rows_operational_feedback(rows) do
    OperatorReviewOperationalFeedback.from_rows(rows)
  end

  defp operational_timeline_rows_operational_feedback(rows) do
    rows
    |> Enum.map(&Map.put_new(&1, "review_type", "operational_timeline_review"))
    |> operator_review_rows_operational_feedback()
  end
end
