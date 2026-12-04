defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ObjectiveGap.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ObjectiveGap.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @satisfaction "objective_satisfaction_report"
  @tradeoff "objective_tradeoff_report"
  @score_term "score_term_report"
  @families [@satisfaction, @tradeoff, @score_term]
  @prefix "source_report_objective_gap_"

  @pressure_fields ~w(
    branch_local_objective_gap_pressure branch_local_downlink_gap_pressure
    branch_local_target_gap_pressure branch_local_collection_latency_gap_pressure
    branch_local_objective_status_pressure branch_local_score_term_pressure
    branch_local_routing_pressure
  )

  @gap_row_fields ~w(downlink_gap_row_count target_gap_row_count collection_latency_gap_row_count)

  @routing_fields ~w(ground_station_counts target_counts collection_counts source_activity_id_counts)

  @gap_row_counts for field <- @gap_row_fields, do: {field, :count, field}
  @routing_counts for field <- @routing_fields, do: {field, :merge_count_maps, field}

  # {family, output prefix, [{output suffix, operation, source field}]}
  @family_fields [
    {@satisfaction, "source_report_objective_satisfaction_",
     [{"gap_row_count", :count, "gap_row_count"}] ++
       @gap_row_counts ++
       [
         {"status_counts", :merge_count_maps, "status_counts"},
         {"objective_type_counts", :merge_count_maps, "objective_type_counts"}
       ] ++ @routing_counts},
    {@tradeoff, "source_report_objective_tradeoff_", @gap_row_counts ++ @routing_counts},
    {@score_term, "source_report_score_term_",
     @gap_row_counts ++
       [{"term_key_counts", :merge_count_maps, "term_key_counts"}] ++
       @routing_counts}
  ]

  def source_report_fields(source_reports) do
    summary =
      Summary.summary(
        Map.get(source_reports, @satisfaction, %{}),
        Map.get(source_reports, @tradeoff, %{}),
        Map.get(source_reports, @score_term, %{})
      )

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(objective_gap_fields(source_reports))
    |> Map.merge(
      Enum.reduce(@family_fields, %{}, fn {family, prefix, specs}, fields ->
        Map.merge(fields, SourceReportProjection.project(source_reports, family, prefix, specs))
      end)
    )
  end

  # Fields aggregated across the three objective-gap families.
  defp objective_gap_fields(source_reports) do
    count = &(SourceReportProjection.value(:count, source_reports, &1, &2) || 0)

    family_total = fn families, field ->
      families |> Enum.map(&count.(&1, field)) |> Enum.sum()
    end

    gap_row_counts = Map.new(@gap_row_fields, &{@prefix <> &1, family_total.(@families, &1)})

    routed_gap_signal_count =
      count.(@satisfaction, "gap_row_count") +
        (@gap_row_fields |> Enum.map(&family_total.([@tradeoff, @score_term], &1)) |> Enum.sum())

    routing_counts =
      Map.new(@routing_fields, fn field ->
        {@prefix <> field,
         @families
         |> Enum.map(&SourceReportProjection.value(:merge_count_maps, source_reports, &1, field))
         |> Summary.merge_count_maps()}
      end)

    %{
      (@prefix <> "contracts") =>
        @families
        |> Enum.map(&SourceReportProjection.value(:field, source_reports, &1, "contract"))
        |> Enum.reject(&is_nil/1)
        |> Summary.sorted_string_values(),
      (@prefix <> "count") => identity_count(source_reports, "count"),
      (@prefix <> "row_count") => identity_count(source_reports, "row_count"),
      (@prefix <> "paths") => identity_paths(source_reports),
      (@prefix <> "routed_gap_signal_count") => routed_gap_signal_count
    }
    |> Map.merge(gap_row_counts)
    |> Map.merge(routing_counts)
  end

  defp identity_count(source_reports, field) do
    @families
    |> Enum.map(&SourceReportProjection.value(:identity_count, source_reports, &1, field))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      counts -> Enum.sum(counts)
    end
  end

  defp identity_paths(source_reports) do
    complete = Enum.filter(@families, &identity_counts?(source_reports, &1))
    summaries = Enum.map(complete, &Map.get(source_reports, &1, %{}))

    if Enum.any?(summaries, &Map.has_key?(&1, "paths")) do
      paths =
        summaries
        |> Enum.flat_map(&List.wrap(Map.get(&1, "paths")))
        |> Summary.sorted_string_values()

      if paths != [] or Enum.any?(summaries, &(Map.get(&1, "paths") == [])), do: paths
    end
  end

  defp identity_counts?(source_reports, family) do
    case Map.get(source_reports, family) do
      %{} = summary ->
        not is_nil(Map.get(summary, "count")) and not is_nil(Map.get(summary, "row_count"))

      _summary ->
        false
    end
  end
end
