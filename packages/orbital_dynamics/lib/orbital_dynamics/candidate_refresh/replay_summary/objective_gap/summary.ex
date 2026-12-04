defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ObjectiveGap.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @gap_row_fields ~w(downlink_gap_row_count target_gap_row_count collection_latency_gap_row_count)

  @routing_fields ~w(ground_station_counts target_counts collection_counts source_activity_id_counts)

  @default_contracts ~w(
    objective_satisfaction_report.v1 objective_tradeoff_report.v1 score_term_report.v1
  )

  def summary(satisfaction_summary, tradeoff_summary, score_term_summary) do
    summaries = [satisfaction_summary, tradeoff_summary, score_term_summary]
    total = fn field -> summaries |> Enum.map(&summary_integer(&1, field)) |> Enum.sum() end

    gap_counts = Map.new(@gap_row_fields, &{&1, total.(&1)})
    satisfaction_gap_count = summary_integer(satisfaction_summary, "gap_row_count")

    tradeoff_counts =
      Map.new(
        @gap_row_fields,
        &{"objective_tradeoff_" <> &1, summary_integer(tradeoff_summary, &1)}
      )

    score_term_counts =
      Map.new(@gap_row_fields, &{"score_term_" <> &1, summary_integer(score_term_summary, &1)})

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
        |> Enum.map(fn {summary, default} -> source_report_summary_contract(summary, default) end)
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
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(gap_counts)
    |> Map.merge(tradeoff_counts)
    |> Map.merge(score_term_counts)
    |> Map.merge(routing_counts)
    |> ValueEncoding.compact_nil_values()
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

  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(value) do
          {parsed, ""} -> parsed
          _other -> 0
        end

      _other ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
