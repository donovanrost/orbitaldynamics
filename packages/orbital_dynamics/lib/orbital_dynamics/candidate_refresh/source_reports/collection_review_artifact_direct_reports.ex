defmodule OrbitalDynamics.CandidateRefresh.SourceReports.CollectionReviewArtifactDirectReports do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection

  def reports(refresh, entries, source_key, artifact_key),
    do:
      ReportCollection.direct_reports(
        refresh,
        ReportCollection.direct_paths([source_key, artifact_key]),
        entries
      )
end
