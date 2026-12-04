defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactReviewCollection do
  @moduledoc false

  # Contact filter, allocation, contention and contention resolution reports of
  # a candidate refresh, each `{path, report}` (see ContactNetworkCollection).

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactAllocation
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactContention
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactContentionResolution
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactFilter

  defdelegate contact_allocation_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: ContactAllocation,
    as: :reports

  defdelegate contact_filter_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: ContactFilter,
    as: :reports

  defdelegate contact_contention_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: ContactContention,
    as: :reports

  defdelegate contact_contention_resolution_reports(
                refresh,
                source_result_artifacts_fun,
                inherit_fun
              ),
              to: ContactContentionResolution,
              as: :reports
end
