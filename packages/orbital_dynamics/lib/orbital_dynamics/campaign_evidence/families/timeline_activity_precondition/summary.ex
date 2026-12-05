defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.Summary do
  @moduledoc """
  The summary declaration of the `timeline_activity_precondition_summary.v1` summaries of a
  candidate refresh (see `Orbital.Lineage.Summary`). Precondition counts, statuses and types
  come from a summary's precondition rows (`preconditions`, or those of its `rows`) when it has
  any, and from its own fields otherwise.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate

  # Precondition statuses counted: {summary count field, row status}.
  @status_counts [
    {"blocked_precondition_count", "blocked"},
    {"review_precondition_count", "review_required"}
  ]

  # Precondition types by status: {summary field, summary types field, row status}.
  @type_counts [
    {"blocked_precondition_type_counts", "blocked_precondition_types", "blocked"},
    {"review_precondition_type_counts", "review_precondition_types", "review_required"}
  ]

  # Identifier lists counted by value: {summary field, summary list field}.
  @id_list_counts [
    {"dependency_activity_id_counts", "dependency_activity_ids"},
    {"dependency_timeline_id_counts", "dependency_timeline_ids"},
    {"exclusive_with_activity_id_counts", "exclusive_with_activity_ids"},
    {"exclusive_with_timeline_id_counts", "exclusive_with_timeline_ids"},
    {"duplicate_dependency_activity_id_counts", "duplicate_dependency_activity_ids"},
    {"duplicate_dependency_timeline_id_counts", "duplicate_dependency_timeline_ids"},
    {"duplicate_exclusivity_activity_id_counts", "duplicate_exclusivity_activity_ids"},
    {"duplicate_exclusivity_timeline_id_counts", "duplicate_exclusivity_timeline_ids"}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:derived, "timeline_activity_precondition_summary.v1"},
        trust: :report,
        counts: false
      },
      steps: [
        {:fields,
         [
           {"source_summary_model_counts", :count_maps, {:token, "model"}},
           {"source_summary_schema_contract_counts", :count_maps, {:token, "schema_contract"}},
           {"row_count", :sum_count, &row_count/1}
         ] ++
           for(
             {field, status} <- @status_counts,
             do: {field, :sum_count, &precondition_count(&1, field, status)}
           ) ++
           [
             {"precondition_status_counts", :count_maps, {:tokens, &precondition_status/1}}
           ] ++
           for(
             {field, types_field, status} <- @type_counts,
             do: {field, :count_maps, {:tokens, &precondition_types(&1, types_field, status)}}
           ) ++
           [
             {"invalid_activity_input_count", :sum_count, &invalid_input_count/1},
             {"invalid_activity_input_reasons", {:or_empty, :strings}, &invalid_input_reasons/1},
             {"invalid_activity_input_reason_counts", :count_maps,
              {:tokens, &invalid_input_reasons/1}},
             {"allow_overlap_counts", :count_maps, {:tokens, &allow_overlap/1}},
             {"activity_id_counts", :count_maps, {:tokens, &identity_values(&1, "activity_id")}},
             {"timeline_id_counts", :count_maps, {:tokens, &identity_values(&1, "timeline_id")}}
           ] ++
           for(
             {field, list_field} <- @id_list_counts,
             do: {field, :count_maps, {:tokens, list_field}}
           )}
      ]
    }
  end

  defp row_count(%{"preconditions" => preconditions}) when is_list(preconditions),
    do: length(preconditions)

  defp row_count(_summary), do: 0

  defp precondition_rows(%{"preconditions" => rows}) when is_list(rows), do: map_rows(rows)

  defp precondition_rows(%{"rows" => rows}) when is_list(rows) do
    rows
    |> Enum.flat_map(fn
      %{} = row -> List.wrap(Map.get(row, "preconditions"))
      _row -> []
    end)
    |> map_rows()
  end

  defp precondition_rows(_summary), do: []

  defp map_rows(rows) do
    Enum.filter(rows, &is_map/1)
  end

  defp precondition_count(summary, count_field, status) do
    case precondition_rows(summary) do
      [] -> summary[count_field]
      rows -> Enum.count(rows, &status?(&1, status))
    end
  end

  defp precondition_status(summary) do
    case precondition_rows(summary) do
      [] ->
        Map.get(summary, "precondition_status")

      rows ->
        cond do
          Enum.any?(rows, &status?(&1, "blocked")) -> "blocked"
          Enum.any?(rows, &status?(&1, "review_required")) -> "review_required"
          true -> "clear"
        end
    end
  end

  defp precondition_types(summary, types_field, status) do
    case precondition_rows(summary) do
      [] ->
        Map.get(summary, types_field, [])

      rows ->
        rows
        |> Enum.filter(&status?(&1, status))
        |> Enum.map(&Map.get(&1, "type"))
        |> Aggregate.strings()
        |> List.wrap()
    end
  end

  defp status?(row, status), do: row["status"] == status

  defp invalid_input_count(summary) do
    case Encoding.numeric_or_nil(summary["invalid_activity_input_count"]) do
      nil -> if Map.get(summary, "invalid_activity_input") == true, do: 1, else: 0
      count -> count
    end
  end

  defp invalid_input_reasons(summary) do
    (List.wrap(Map.get(summary, "invalid_activity_input_reasons")) ++
       List.wrap(Map.get(summary, "invalid_activity_input_reason")))
    |> Aggregate.strings()
    |> List.wrap()
  end

  defp allow_overlap(summary) do
    case Map.get(summary, "allow_overlap") do
      value when is_boolean(value) -> [to_string(value)]
      value when is_binary(value) and value != "" -> [value]
      _value -> []
    end
  end

  defp identity_values(summary, field) do
    [Map.get(summary, field), get_in(summary, ["timeline_identity", field])]
  end
end
