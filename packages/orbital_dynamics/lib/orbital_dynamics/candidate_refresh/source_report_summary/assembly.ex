defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.Assembly do
  @moduledoc false
  # The source report summary: the base fields, the prefixed fields every provenance family
  # contributes (`Families.Provenance`) and, until their migration, the legacy families'.

  alias OrbitalDynamics.CampaignEvidence.Families.Provenance
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  def build(refresh_or_artifact, source_reports) do
    legacy =
      Enum.reduce(legacy(), %{}, fn fields, acc ->
        Map.merge(acc, fields.(refresh_or_artifact, source_reports))
      end)

    SourceReportSummary.base_fields(source_reports)
    |> Map.merge(Provenance.source_report_fields(refresh_or_artifact, source_reports))
    |> Map.merge(legacy)
    |> compact_map()
  end

  defp legacy do
    [
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.ProviderCounteroffer.SourceReportFields.source_report_summary_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactIntent.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContention.SourceReportFields.source_report_summary_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContentionResolution.SourceReportFields.source_report_summary_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.StationCalendar.SourceReportFields.source_report_summary_fields(
          refresh,
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.StationReservation.SourceReportFields.source_report_summary_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.StorageDownlinkPressure.SourceReportFields.source_report_summary_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.ObjectiveGap.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.Freshness.source_report_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.RefreshBudget.source_report_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.ValidationSafetyCase.SourceReportFields.source_report_summary_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.SchemaValidation.source_report_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.OperationalReadiness.SourceReportFields.source_report_summary_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.QualityGate.SourceReportFields.source_report_summary_fields(
          refresh,
          source_reports
        )
      end,
      fn refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.ModelAcceptance.SourceReportFields.source_report_summary_fields(
          refresh,
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineFeedback.SourceReportFields.source_report_summary_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityState.SourceReportFields.source_report_summary_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityLifecycleState.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineLifecycleState.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityPrecondition.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineDependencyImpact.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineIntegrity.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublication.SourceReportFields.Flattened.dependency_id_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublication.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn _refresh, source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineTransitionApplication.SourceReportFields.source_report_fields(
          source_reports
        )
      end,
      fn refresh, _source_reports ->
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePreservation.source_report_flags(
          refresh
        )
      end,
      &__MODULE__.single_state_fields/2,
      &__MODULE__.publication_context_fields/2
    ]
  end

  @single_states [
    {"timeline_activity_status_state", "timeline_activity_status_state.v1",
     "artifact_only_timeline_activity_status_state", "activity_status_state_application",
     "not_granted_by_timeline_activity_status_state_replay_summary"},
    {"timeline_activity_approval_state", "timeline_activity_approval_state.v1",
     "artifact_only_timeline_activity_approval_state", "activity_approval_state_application",
     "not_granted_by_timeline_activity_approval_state_replay_summary"}
  ]

  @doc false
  def single_state_fields(refresh, source_reports) do
    Enum.reduce(@single_states, %{}, fn {family, contract, model, application, authority}, acc ->
      acc
      |> Map.merge(
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivitySingleState.SourceReportFields.source_report_pressure_fields(
          refresh,
          source_reports,
          family,
          contract,
          model,
          application,
          authority
        )
      )
      |> Map.merge(
        OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivitySingleState.SourceReportFields.source_report_fields(
          refresh,
          source_reports,
          family,
          contract,
          model
        )
      )
    end)
  end

  @doc false
  def publication_context_fields(_refresh, source_reports) do
    for {family, prefix} <- [
          {"operational_readiness_report", "source_report_operational_readiness"},
          {"quality_gate_report", "source_report_quality_gate"}
        ],
        reduce: %{} do
      acc ->
        Map.merge(
          acc,
          OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublicationContext.SourceReportFields.source_report_fields(
            source_reports,
            family,
            prefix
          )
        )
    end
  end
end
