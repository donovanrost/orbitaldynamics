defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.Freshness do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.Common

  @name "freshness"

  @pressure_fields ~w(
    branch_local_stale_pressure branch_local_unknown_pressure branch_local_freshness_pressure
  )

  @source_report_fields [
    {"status_counts", :merge_count_maps, "status_counts"},
    {"stale_reason_count", :count, "stale_reason_count"},
    {"stale_reasons", :merge_string_lists, "stale_reasons"},
    {"stale_reason_counts", :merge_count_maps, "stale_reason_counts"},
    {"unknown_reason_count", :count, "unknown_reason_count"},
    {"unknown_reasons", :merge_string_lists, "unknown_reasons"},
    {"unknown_reason_counts", :merge_count_maps, "unknown_reason_counts"}
  ]

  @count_fields ~w(stale_reason_count unknown_reason_count)
  @map_fields ~w(status_counts stale_reason_counts unknown_reason_counts)
  @list_fields ~w(stale_reasons unknown_reasons)

  def from_refresh(refresh_or_artifact),
    do: Common.replay(refresh_or_artifact, @name, &summary/3)

  def source_report_fields(refresh_or_artifact, source_reports) do
    Common.source_report_fields(
      refresh_or_artifact,
      source_reports,
      @name,
      &summary/3,
      @pressure_fields,
      @source_report_fields
    )
  end

  def summary(freshness_summary, summary_source, replay_scope) do
    fields =
      Map.new(@count_fields, &{&1, Common.summary_integer(freshness_summary, &1)})
      |> Map.merge(Map.new(@map_fields, &{&1, Map.get(freshness_summary, &1, %{})}))
      |> Map.merge(Map.new(@list_fields, &{&1, Map.get(freshness_summary, &1, [])}))

    stale = pressure?(fields, "stale")
    unknown = pressure?(fields, "unknown")

    Common.summary(
      @name,
      freshness_summary,
      summary_source,
      replay_scope,
      Map.merge(fields, %{
        "branch_local_stale_pressure" => stale,
        "branch_local_unknown_pressure" => unknown,
        "branch_local_freshness_pressure" => stale or unknown
      })
    )
  end

  # `status` ("stale" or "unknown") appears in the status counts or its reasons.
  defp pressure?(fields, status) do
    Common.summary_integer(fields["status_counts"], status) +
      fields[status <> "_reason_count"] > 0 or fields[status <> "_reasons"] != [] or
      map_size(fields[status <> "_reason_counts"]) > 0
  end
end
