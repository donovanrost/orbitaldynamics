defmodule Orbital.CampaignEvidence.Families.TimelineActivityState.Summary do
  @moduledoc """
  The summary declaration of the timeline activity state inputs of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one state; the lifecycle state family
  (`Families.TimelineActivityLifecycleState.Summary`) shares it. A state either carries `rows` or
  is itself the single row.
  """

  alias __MODULE__.Report

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [sorted_string_values: 1]

  # Activity state row values counted by value: {summary field, row path}.
  @activity_value_counts [
    {"state_status_counts", ["state_status"]},
    {"transition_decision_counts", ["transition_decision"]},
    {"planned_status_category_counts", ["planned_status_category"]},
    {"realized_status_category_counts", ["realized_status_category"]},
    {"planned_approval_category_counts", ["planned_approval_category"]},
    {"realized_approval_category_counts", ["realized_approval_category"]},
    {"status_transition_category_counts", ["status_transition", "transition_category"]},
    {"approval_transition_category_counts", ["approval_transition", "transition_category"]},
    {"required_operator_action_counts", ["required_operator_action"]},
    {"import_action_counts", ["import_action"]}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{contract: {:constant, nil}, trust: :report, counts: false},
      steps: [
        {:put, "contract", &contract/1},
        {:fields,
         [
           {"source_summary_model_counts", :count_maps, {:token, "model"}},
           {"source_summary_schema_contract_counts", :count_maps, {:token, "schema_contract"}},
           {"row_count", :sum_count, &Report.row_count/1},
           {"review_required_count", :sum_count, &review_required_row_count/1},
           {"invalid_activity_input_count", :sum_count, &invalid_activity_input_count/1},
           {"invalid_activity_input_reason_counts", :count_maps,
            {:tokens, &invalid_input_reasons/1}},
           {"invalid_activity_input_reasons", :strings, &invalid_input_reasons/1}
         ] ++
           for(
             {field, path} <- @activity_value_counts,
             do: {field, :count_maps, {:tokens, &row_values(&1, path)}}
           ) ++
           [
             {"activity_id_counts", :count_maps, {:tokens, &row_activity_ids/1}},
             {"timeline_id_counts", :count_maps, {:tokens, &row_timeline_ids/1}},
             {"review_activity_id_counts", :count_maps, {:tokens, &review_row_activity_ids/1}}
           ]},
        {:put, "action_routing", &action_routing/1}
      ]
    }
  end

  @doc "The unique schema contract of the states, `nil` for none or several."
  def contract(states) do
    states
    |> Enum.map(&Map.get(&1, "schema_contract"))
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      _contracts -> nil
    end
  end

  @doc "The routes (review count, ids, transition categories) per required operator action."
  def action_route(rows) do
    %{
      "review_count" => length(rows),
      "activity_ids" => rows |> Enum.flat_map(&Report.activity_ids/1) |> sorted_string_values(),
      "timeline_ids" => rows |> Enum.flat_map(&Report.timeline_ids/1) |> sorted_string_values(),
      "status_transition_categories" => transition_categories(rows, "status_transition"),
      "approval_transition_categories" => transition_categories(rows, "approval_transition")
    }
  end

  defp transition_categories(rows, field) do
    rows |> Enum.map(&get_in(&1, [field, "transition_category"])) |> sorted_string_values()
  end

  defp invalid_input_reasons(state) do
    state
    |> Report.rows()
    |> Enum.flat_map(&Report.invalid_activity_input_reasons/1)
    |> sorted_string_values()
  end

  defp review_required_row_count(state),
    do: state |> Report.rows() |> Enum.count(&Report.review_required?/1)

  defp invalid_activity_input_count(state),
    do: state |> Report.rows() |> Enum.map(&Report.invalid_activity_input_count/1) |> Enum.sum()

  defp row_values(state, path), do: state |> Report.rows() |> Enum.map(&get_in(&1, path))

  defp row_activity_ids(state),
    do: state |> Report.rows() |> Enum.flat_map(&Report.activity_ids/1)

  defp row_timeline_ids(state),
    do: state |> Report.rows() |> Enum.flat_map(&Report.timeline_ids/1)

  defp review_row_activity_ids(state) do
    state
    |> Report.rows()
    |> Enum.filter(&Report.review_required?/1)
    |> Enum.flat_map(&Report.activity_ids/1)
  end

  defp action_routing(states) do
    states
    |> Enum.flat_map(&Report.rows/1)
    |> Enum.filter(&Report.present_action?/1)
    |> Enum.group_by(&Map.get(&1, "required_operator_action"))
    |> Map.delete(nil)
    |> Map.delete("none")
    |> Map.new(fn {action, rows} -> {action, action_route(rows)} end)
    |> case do
      routes when map_size(routes) == 0 -> nil
      routes -> routes
    end
  end
end
