defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ResultArtifactCollection do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection

  @doc "The refresh's source result artifacts as `{path, artifact}`, keys stringified."
  def reports(refresh) do
    ReportCollection.direct_reports(
      refresh,
      ReportCollection.direct_paths(["source_result_artifact", "result_artifact"]),
      fn path, artifact_or_artifacts ->
        EntryFallbacks.entries(path, artifact_or_artifacts, fn entry_path, entry_artifact ->
          {entry_path, ReportCollection.stringify_keys(entry_artifact)}
        end)
      end
    )
  end
end
