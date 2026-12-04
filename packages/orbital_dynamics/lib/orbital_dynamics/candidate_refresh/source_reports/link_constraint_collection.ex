defmodule OrbitalDynamics.CandidateRefresh.SourceReports.LinkConstraintCollection do
  @moduledoc false

  # Constraint and link capacity reports of a candidate refresh, each
  # `{path, report}` (see ContactNetworkCollection).

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Constraint
  alias OrbitalDynamics.CandidateRefresh.SourceReports.LinkCapacity

  defdelegate constraint_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: Constraint,
    as: :reports

  defdelegate link_capacity_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: LinkCapacity,
    as: :reports
end
