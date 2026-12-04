defmodule OrbitalDynamics.CandidateRefresh.SourceReports.CollectionReviewArtifactTraversal do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection

  defdelegate reports(
                refresh,
                source_result_artifacts_fun,
                inherit_result_artifact_trust_boundary_fun,
                entries,
                source_key,
                artifact_key
              ),
              to: ReportCollection,
              as: :review_artifact_reports
end
