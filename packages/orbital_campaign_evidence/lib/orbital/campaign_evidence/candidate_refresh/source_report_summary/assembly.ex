defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Assembly do
  @moduledoc false
  # The source report summary: the base fields, the prefixed fields every provenance family
  # contributes (`Families.Provenance`) and the timeline preservation flags.

  alias Orbital.CampaignEvidence.Families.Provenance
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary
  alias Orbital.CampaignEvidence.CandidateRefresh.TimelinePreservationInput

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  def build(refresh_or_artifact, source_reports) do
    SourceReportSummary.base_fields(source_reports)
    |> Map.merge(Provenance.source_report_fields(refresh_or_artifact, source_reports))
    |> Map.merge(TimelinePreservationInput.source_report_fields(refresh_or_artifact))
    |> compact_map()
  end
end
