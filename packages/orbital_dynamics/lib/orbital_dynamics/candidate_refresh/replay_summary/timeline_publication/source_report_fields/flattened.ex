defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublication.SourceReportFields.Flattened do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublication.SourceReportFields

  defdelegate dependency_id_fields(source_reports), to: SourceReportFields
end
