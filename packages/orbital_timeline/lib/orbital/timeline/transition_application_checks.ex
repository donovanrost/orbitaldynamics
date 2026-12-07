defmodule Orbital.Timeline.TransitionApplicationChecks do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  def validate_timeline_transition_application_report(issues, path, report) do
    Orbital.Timeline.Contracts.TimelineTransitionApplicationReportContracts.validate(
      issues,
      path,
      report,
      timeline_report_model_limits(),
      &Orbital.Timeline.Contracts.TimelineTransitionApplicationReportCountContracts.validate/3,
      fn child_issues, child_path, activity ->
        validate_timeline_transition_selected_activity(
          child_issues,
          child_path,
          activity
        )
      end,
      fn child_issues, child_path, row ->
        validate_timeline_transition_application_row(child_issues, child_path, row)
      end
    )
  end

  def validate_timeline_transition_application_summary(issues, path, summary) do
    Orbital.Timeline.Contracts.TimelineTransitionApplicationSummaryContracts.validate(
      issues,
      path,
      summary,
      timeline_report_model_limits(),
      fn child_issues, child_path, row ->
        validate_timeline_transition_application_row(child_issues, child_path, row)
      end
    )
  end

  def validate_optional_timeline_transition_application_report(issues, _path, nil),
    do: issues

  def validate_optional_timeline_transition_application_report(
        issues,
        path,
        %{} = report
      ),
      do: validate_timeline_transition_application_report(issues, path, report)

  def validate_optional_timeline_transition_application_report(
        issues,
        path,
        _report
      ),
      do: [error(path, "must be an object") | issues]

  def validate_optional_timeline_transition_application_summary_source(
        issues,
        _path,
        nil
      ),
      do: issues

  def validate_optional_timeline_transition_application_summary_source(
        issues,
        path,
        %{} = summary
      ),
      do: validate_timeline_transition_application_summary(issues, path, summary)

  def validate_optional_timeline_transition_application_summary_source(
        issues,
        path,
        _summary
      ),
      do: [error(path, "must be an object") | issues]

  def validate_timeline_transition_selected_activity(issues, path, activity) do
    Orbital.Timeline.Contracts.TimelineTransitionSelectedActivityContracts.validate(
      issues,
      path,
      activity,
      &Orbital.Timeline.Contracts.TimelineContextValidation.validate_optional_activity_context/4,
      &Orbital.Activity.Contracts.TimelineIntegrityEvidenceContracts.validate/3
    )
  end

  def validate_timeline_transition_application_row(issues, path, row) do
    Orbital.Timeline.Contracts.TimelineTransitionApplicationRowContracts.validate(
      issues,
      path,
      row,
      &Orbital.Timeline.Contracts.TimelineContextValidation.validate_optional_lifecycle_transition/4,
      &Orbital.Timeline.Contracts.TimelineContextValidation.validate_optional_protection_decision/4,
      &Orbital.Timeline.Contracts.TimelineIdentityCollisionContracts.validate_fields/3,
      &validate_selected_timeline_integrity_fields/3,
      &Orbital.Timeline.Contracts.TimelineDiffRowContracts.validate/3
    )
    |> Orbital.Timeline.RevisionSpec.Checks.validate_optional(
      path <> ".timeline_revision",
      Map.get(row, "timeline_revision")
    )
  end

  def validate_selected_timeline_integrity_fields(issues, path, row) do
    Orbital.Timeline.Contracts.TimelineSelectedIntegrityContracts.validate(
      issues,
      path,
      row
    )
  end

  def validate_optional_timeline_transition_application_row(issues, _path, nil),
    do: issues

  def validate_optional_timeline_transition_application_row(issues, path, %{} = row),
    do: validate_timeline_transition_application_row(issues, path, row)

  def validate_optional_timeline_transition_application_row(issues, path, _row),
    do: [error(path, "must be an object") | issues]

  def validate_optional_timeline_integrity_source_row(issues, _path, nil), do: issues

  def validate_optional_timeline_integrity_source_row(issues, path, %{} = row),
    do:
      Orbital.Timeline.IntegrityReportSpec.Checks.validate_row(
        issues,
        path,
        row
      )

  def validate_optional_timeline_integrity_source_row(issues, path, _row),
    do: [error(path, "must be an object") | issues]

  defp timeline_report_model_limits do
    Orbital.Timeline.capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end
end
