defmodule Orbital.CampaignEvidence.Families.ObjectiveGap.Provenance do
  @moduledoc """
  The provenance stage of the objective gap: a view over the summaries of the objective
  satisfaction, objective tradeoff and score term families together, so it declares its own
  `replay_fun` and `fields_fun` (see `Orbital.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.Lineage.Project
  alias Orbital.CampaignEvidence.Families.Provenance
  alias Orbital.CampaignEvidence.Common.TokenEncoding, as: ValueEncoding

  @gap_row_fields ~w(downlink_gap_row_count target_gap_row_count collection_latency_gap_row_count)

  @routing_fields ~w(ground_station_counts target_counts collection_counts source_activity_id_counts)

  @default_contracts ~w(
    objective_satisfaction_report.v1 objective_tradeoff_report.v1 score_term_report.v1
  )

  defp summary(satisfaction_summary, tradeoff_summary, score_term_summary) do
    summaries = [satisfaction_summary, tradeoff_summary, score_term_summary]
    total = fn field -> summaries |> Enum.map(&Project.integer(&1, field)) |> Enum.sum() end

    gap_counts = Map.new(@gap_row_fields, &{&1, total.(&1)})
    satisfaction_gap_count = Project.integer(satisfaction_summary, "gap_row_count")

    tradeoff_counts =
      Map.new(
        @gap_row_fields,
        &{"objective_tradeoff_" <> &1, Project.integer(tradeoff_summary, &1)}
      )

    score_term_counts =
      Map.new(@gap_row_fields, &{"score_term_" <> &1, Project.integer(score_term_summary, &1)})

    routed_gap_signal_count =
      satisfaction_gap_count + Enum.sum(Map.values(tradeoff_counts)) +
        Enum.sum(Map.values(score_term_counts))

    routing_counts =
      Map.new(@routing_fields, fn field ->
        {field, summaries |> Enum.map(&Map.get(&1, field)) |> merge_count_maps() || %{}}
      end)

    status_counts = Map.get(satisfaction_summary, "status_counts", %{})
    objective_type_counts = Map.get(satisfaction_summary, "objective_type_counts", %{})
    term_key_counts = Map.get(score_term_summary, "term_key_counts", %{})

    objective_status_pressure =
      map_size(status_counts) > 0 or map_size(objective_type_counts) > 0

    score_term_pressure = map_size(term_key_counts) > 0
    routing_pressure = Enum.any?(@routing_fields, &(map_size(Map.fetch!(routing_counts, &1)) > 0))

    %{
      "model" => "artifact_only_candidate_refresh_objective_gap_replay_summary",
      "source" => "candidate_refresh.source_report_provenance.objective_gap_reports",
      "contracts" =>
        summaries
        |> Enum.zip(@default_contracts)
        |> Enum.map(fn {summary, default} -> contract(summary, default) end)
        |> Enum.reject(&is_nil/1),
      "source_report_count" => total.("count"),
      "source_report_row_count" => total.("row_count"),
      "source_report_paths" =>
        summaries |> Enum.flat_map(&(Map.get(&1, "paths") || [])) |> sorted_string_values(),
      "routed_gap_signal_count" => routed_gap_signal_count,
      "objective_satisfaction_gap_row_count" => satisfaction_gap_count,
      "objective_satisfaction_status_counts" => status_counts,
      "objective_satisfaction_objective_type_counts" => objective_type_counts,
      "score_term_key_counts" => term_key_counts,
      "trust_boundary_status_counts" =>
        summaries
        |> Enum.map(&Map.get(&1, "trust_boundary_status"))
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.frequencies()
        |> non_empty_map(),
      "trust_boundaries" =>
        summaries
        |> Enum.flat_map(&(Map.get(&1, "trust_boundaries") || []))
        |> sorted_string_values(),
      "branch_local_objective_gap_pressure" =>
        routed_gap_signal_count > 0 or objective_status_pressure or score_term_pressure or
          routing_pressure,
      "branch_local_downlink_gap_pressure" => gap_counts["downlink_gap_row_count"] > 0,
      "branch_local_target_gap_pressure" => gap_counts["target_gap_row_count"] > 0,
      "branch_local_collection_latency_gap_pressure" =>
        gap_counts["collection_latency_gap_row_count"] > 0,
      "branch_local_objective_status_pressure" => objective_status_pressure,
      "branch_local_score_term_pressure" => score_term_pressure,
      "branch_local_routing_pressure" => routing_pressure,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => "objective_gap_source_report_provenance_only",
        "operator_authority" => "not_granted_by_objective_gap_replay_summary",
        "objective_generation" => "not_performed_by_summary",
        "score_recalculation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_objective_gap_replay_summary",
        "scheduler_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(gap_counts)
    |> Map.merge(tradeoff_counts)
    |> Map.merge(score_term_counts)
    |> Map.merge(routing_counts)
    |> Encoding.compact_map()
  end

  @doc """
  Merges count maps across the objective-gap families: integer counts are added
  per key, `nil` when nothing remains (the per-family merge of
  `SourceReportProjection`'s `:merge_count_maps`, applied across families).
  """
  def merge_count_maps(count_maps) do
    count_maps
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn count_map, acc ->
      Enum.reduce(count_map, acc, fn {key, value}, acc ->
        Map.update(acc, key, value, fn
          current when is_integer(current) and is_integer(value) -> current + value
          current -> current
        end)
      end)
    end)
    |> non_empty_map()
  end

  @doc "Encoded values without `nil` or `\"\"`, de-duplicated and sorted."
  def sorted_string_values(values) do
    values
    |> Enum.map(&ValueEncoding.encode_value_preserving_lists/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  @satisfaction "objective_satisfaction_report"
  @tradeoff "objective_tradeoff_report"
  @score_term "score_term_report"
  @families [@satisfaction, @tradeoff, @score_term]
  @source_prefix "source_report_objective_gap_"

  @pressure_fields ~w(
    branch_local_objective_gap_pressure branch_local_downlink_gap_pressure
    branch_local_target_gap_pressure branch_local_collection_latency_gap_pressure
    branch_local_objective_status_pressure branch_local_score_term_pressure
    branch_local_routing_pressure
  )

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

  defp contract(summary, default) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp contract(_summary, _default), do: nil

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "objective_gap_reports",
      name: "objective_gap",
      replay_fun: fn refresh ->
        source_reports = Provenance.source_reports(refresh)

        summary(
          Map.get(source_reports, @satisfaction, %{}),
          Map.get(source_reports, @tradeoff, %{}),
          Map.get(source_reports, @score_term, %{})
        )
      end,
      fields_fun: fn _refresh, source_reports -> source_report_fields(source_reports) end
    }
  end

  defp source_report_fields(source_reports) do
    summary =
      summary(
        Map.get(source_reports, @satisfaction, %{}),
        Map.get(source_reports, @tradeoff, %{}),
        Map.get(source_reports, @score_term, %{})
      )

    @pressure_fields
    |> Map.new(&{@source_prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(objective_gap_fields(source_reports))
    |> Map.merge(
      Enum.reduce(@family_fields, %{}, fn {family, prefix, specs}, fields ->
        Map.merge(fields, Project.project(source_reports, family, prefix, specs))
      end)
    )
  end

  # Fields aggregated across the three objective-gap families.
  defp objective_gap_fields(source_reports) do
    count = &(Project.value(:count, source_reports, &1, &2) || 0)

    family_total = fn families, field ->
      families |> Enum.map(&count.(&1, field)) |> Enum.sum()
    end

    gap_row_counts =
      Map.new(@gap_row_fields, &{@source_prefix <> &1, family_total.(@families, &1)})

    routed_gap_signal_count =
      count.(@satisfaction, "gap_row_count") +
        (@gap_row_fields |> Enum.map(&family_total.([@tradeoff, @score_term], &1)) |> Enum.sum())

    routing_counts =
      Map.new(@routing_fields, fn field ->
        {@source_prefix <> field,
         @families
         |> Enum.map(&Project.value(:merge_count_maps, source_reports, &1, field))
         |> merge_count_maps()}
      end)

    %{
      (@source_prefix <> "contracts") =>
        @families
        |> Enum.map(&Project.value(:field, source_reports, &1, "contract"))
        |> Enum.reject(&is_nil/1)
        |> sorted_string_values(),
      (@source_prefix <> "count") => identity_count(source_reports, "count"),
      (@source_prefix <> "row_count") => identity_count(source_reports, "row_count"),
      (@source_prefix <> "paths") => identity_paths(source_reports),
      (@source_prefix <> "routed_gap_signal_count") => routed_gap_signal_count
    }
    |> Map.merge(gap_row_counts)
    |> Map.merge(routing_counts)
  end

  defp identity_count(source_reports, field) do
    @families
    |> Enum.map(&Project.value(:identity_count, source_reports, &1, field))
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
        |> sorted_string_values()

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
