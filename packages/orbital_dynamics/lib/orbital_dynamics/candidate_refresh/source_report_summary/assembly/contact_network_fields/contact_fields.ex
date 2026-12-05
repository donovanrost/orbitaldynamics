defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.Assembly.ContactNetworkFields.ContactFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Provenance

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactFilter.SourceReportFields,
    as: ContactFilterFields

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactIntent.SourceReportFields,
    as: ContactIntentFields

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ProviderCounteroffer.SourceReportFields,
    as: ProviderCounterofferFields

  def source_report_fields(source_reports) do
    ProviderCounterofferFields.source_report_summary_fields(source_reports)
    |> Map.merge(Provenance.source_report_fields(:contact_allocation, source_reports))
    |> Map.merge(ContactIntentFields.source_report_fields(source_reports))
    |> Map.merge(Provenance.source_report_fields(:link_capacity, source_reports))
    |> Map.merge(ContactFilterFields.source_report_summary_fields(source_reports))
  end
end
