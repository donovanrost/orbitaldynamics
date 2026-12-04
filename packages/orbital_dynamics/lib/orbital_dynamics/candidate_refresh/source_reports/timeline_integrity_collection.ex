defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineIntegrityCollection do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @report_keys ["source_timeline_integrity_report", "timeline_integrity_report"]

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> TimelineCollection.direct_entries(@report_keys, &entries/2)
    |> Kernel.++(
      result_artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      )
    )
    |> TimelineCollection.accepted_reports(&report?/1, &TimelineCollection.stringify_keys/1)
  end

  # Unlike the summary families, the artifact itself also inherits its trust
  # boundary and non-map artifacts are not skipped.
  defp result_artifact_reports(refresh, source_result_artifacts_fun, inherit_fun) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      TimelineCollection.inherited_entries(
        path,
        TimelineCollection.stringify_keys(artifact),
        @report_keys,
        &entries/2,
        inherit_fun
      )
    end)
  end

  defp entries(path, value) do
    TimelineCollection.entries(
      path,
      value,
      &TimelineCollection.stringify_keys_preserving_lists/1,
      &report?/1
    )
  end

  defp report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "timeline_integrity_report.v1"]
  end

  defp report?(_report), do: false
end
