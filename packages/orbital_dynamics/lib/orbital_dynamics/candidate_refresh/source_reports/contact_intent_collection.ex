defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactIntentCollection do
  @moduledoc false

  # Contact intent sources of a candidate refresh, each `{path, source}` (see
  # ContactNetworkCollection).

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactIntent

  defdelegate reports(refresh, source_result_artifacts_fun, inherit_fun), to: ContactIntent
end
