defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ResultArtifactCollection do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  defdelegate reports(refresh), to: Collection, as: :result_artifacts
end
