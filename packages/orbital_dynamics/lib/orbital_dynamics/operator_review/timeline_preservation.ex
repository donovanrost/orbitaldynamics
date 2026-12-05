defmodule OrbitalDynamics.OperatorReview.TimelinePreservation do
  @moduledoc false

  import OrbitalDynamics.OperatorReview.RowSupport, only: [build_package: 4]

  alias OrbitalDynamics.CampaignEvidence.Families.TimelinePreservation.Rows

  defdelegate candidate_refresh_rows(artifact), to: Rows
  defdelegate report_rows(report), to: Rows
  defdelegate status_rows(status, source), to: Rows
  defdelegate source_report_rows(reports, source), to: Rows
  defdelegate source_status_rows(statuses, source), to: Rows

  def report_package(report) do
    {rows, source_artifact_id, provenance} = Rows.report_package_input(report)

    build_package(rows, "timeline_preservation_report.v1", source_artifact_id, provenance)
  end

  def status_package(status) do
    {rows, source_artifact_id, provenance} = Rows.status_package_input(status)

    build_package(rows, "timeline_preservation_status.v1", source_artifact_id, provenance)
  end
end
