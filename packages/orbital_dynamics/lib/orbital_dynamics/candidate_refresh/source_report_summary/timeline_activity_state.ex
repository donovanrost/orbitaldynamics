defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineActivityState do
  @moduledoc false
  # Summarizes the timeline activity state and timeline activity lifecycle state
  # inputs of a candidate refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      count_source_report_values: 1,
      merge_count_maps: 1,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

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

  # Lifecycle state values counted by value: {summary field, state path}.
  @lifecycle_category_counts [
    {"import_action_counts", ["import_action"]},
    {"planned_status_category_counts", ["planned_status_category"]},
    {"realized_status_category_counts", ["realized_status_category"]},
    {"planned_approval_category_counts", ["planned_approval_category"]},
    {"realized_approval_category_counts", ["realized_approval_category"]}
  ]

  @lifecycle_transition_counts [
    {"transition_decision_counts", ["transition_decision"]},
    {"status_transition_decision_counts", ["status_transition_decision"]},
    {"approval_transition_decision_counts", ["approval_transition_decision"]},
    {"status_transition_category_counts", ["status_transition", "transition_category"]},
    {"approval_transition_category_counts", ["approval_transition", "transition_category"]}
  ]

  @lifecycle_protection_counts [
    {"protection_decision_counts", "protection_decision"},
    {"protection_category_counts", "protection_category"}
  ]

  @transition_application_provenance_counts [
    {"transition_application_provenance_helper_counts", "helper"},
    {"transition_application_provenance_category_counts", "transition_category"},
    {"transition_application_provenance_operator_action_reason_counts", "operator_action_reason"}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    states = Enum.map(sources, fn {_path, state} -> state end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _state} -> path end),
      "contract" => contract(states),
      "count" => length(sources),
      "source_summary_model_counts" => count_report_field_values(states, "model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(states, "schema_contract"),
      "trust_boundary_status" => source_report_trust_boundary_status(states),
      "trust_boundaries" => source_report_trust_boundaries(states)
    }

    rows = %{
      "row_count" => sum_report_count(states, &Report.row_count/1),
      "review_required_count" => sum_report_count(states, &review_required_row_count/1),
      "invalid_activity_input_count" => sum_report_count(states, &invalid_activity_input_count/1),
      "invalid_activity_input_reason_counts" =>
        states
        |> Enum.map(&(&1 |> state_invalid_input_reasons() |> count_source_report_values()))
        |> merge_count_maps(),
      "invalid_activity_input_reasons" =>
        states |> Enum.flat_map(&state_invalid_input_reasons/1) |> sorted_string_values()
    }

    value_counts =
      Map.new(@activity_value_counts, fn {field, path} ->
        {field, merge_state_counts(states, &row_values(&1, path))}
      end)

    identities = %{
      "action_routing" => activity_action_routing(states),
      "activity_id_counts" => merge_state_counts(states, &row_activity_ids/1),
      "timeline_id_counts" => merge_state_counts(states, &row_timeline_ids/1),
      "review_activity_id_counts" => merge_state_counts(states, &review_row_activity_ids/1)
    }

    source
    |> Map.merge(rows)
    |> Map.merge(value_counts)
    |> Map.merge(identities)
    |> compact_map()
  end

  def lifecycle_state_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def lifecycle_state_input_summary(sources) do
    states = Enum.map(sources, fn {_path, state} -> state end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _state} -> path end),
      "contract" => contract(states),
      "count" => length(sources)
    }

    actions = %{
      "source_summary_model_counts" => count_report_field_values(states, "model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(states, "schema_contract"),
      "row_count" => length(states),
      "review_required_count" => Enum.count(states, &Report.lifecycle_review_required?/1),
      "required_operator_action_counts" =>
        merge_state_counts(states, &Report.lifecycle_actions/1),
      "action_routing" => lifecycle_action_routing(states),
      "trust_boundary_status" => source_report_trust_boundary_status(states),
      "trust_boundaries" => source_report_trust_boundaries(states)
    }

    invalid_inputs = %{
      "invalid_activity_input_count" =>
        states |> Enum.map(&Report.invalid_activity_input_count/1) |> Enum.sum(),
      "invalid_activity_input_reason_counts" =>
        states
        |> Enum.flat_map(&Report.invalid_activity_input_reasons/1)
        |> count_source_report_values(),
      "invalid_activity_input_reasons" =>
        states
        |> Enum.flat_map(&Report.invalid_activity_input_reasons/1)
        |> sorted_string_values()
    }

    categories = lifecycle_value_counts(states, @lifecycle_category_counts)

    identities = %{
      "activity_id_counts" => merge_state_counts(states, &Report.activity_ids/1),
      "timeline_id_counts" => merge_state_counts(states, &Report.timeline_ids/1),
      "review_activity_id_counts" =>
        states
        |> Enum.filter(&Report.lifecycle_review_required?/1)
        |> merge_state_counts(&Report.activity_ids/1)
    }

    transitions = lifecycle_value_counts(states, @lifecycle_transition_counts)

    protections =
      Map.new(@lifecycle_protection_counts, fn {field, decision_field} ->
        {field,
         merge_state_counts(states, fn state ->
           [
             get_in(state, ["planned_protection_decision", decision_field]),
             get_in(state, ["realized_protection_decision", decision_field])
           ]
         end)}
      end)

    provenance_count =
      states
      |> Enum.map(&(&1 |> Report.transition_application_provenance() |> length()))
      |> Enum.sum()

    provenance =
      @transition_application_provenance_counts
      |> Map.new(fn {field, provenance_field} ->
        {field,
         merge_state_counts(states, fn state ->
           state
           |> Report.transition_application_provenance()
           |> Enum.map(&Map.get(&1, provenance_field))
         end)}
      end)
      |> Map.put("transition_application_provenance_count", non_zero_count(provenance_count))

    source
    |> Map.merge(actions)
    |> Map.merge(invalid_inputs)
    |> Map.merge(categories)
    |> Map.merge(identities)
    |> Map.merge(transitions)
    |> Map.merge(protections)
    |> Map.merge(provenance)
    |> compact_map()
  end

  defp contract(states) do
    states
    |> Enum.map(&Map.get(&1, "schema_contract"))
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      _contracts -> nil
    end
  end

  defp state_invalid_input_reasons(state) do
    state
    |> Report.rows()
    |> Enum.flat_map(&Report.invalid_activity_input_reasons/1)
    |> sorted_string_values()
  end

  defp review_required_row_count(state),
    do: state |> Report.rows() |> Enum.count(&Report.review_required?/1)

  defp invalid_activity_input_count(state) do
    state
    |> Report.rows()
    |> Enum.map(&Report.invalid_activity_input_count/1)
    |> Enum.sum()
  end

  defp row_values(state, path), do: state |> Report.rows() |> Enum.map(&value_at(&1, path))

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

  defp value_at(map, [field]), do: Map.get(map, field)
  defp value_at(map, path), do: get_in(map, path)

  # Counts each state's values, then merges the per-state counts.
  defp merge_state_counts(states, state_values) do
    states
    |> Enum.map(&(&1 |> state_values.() |> count_source_report_values()))
    |> merge_count_maps()
  end

  defp lifecycle_value_counts(states, fields) do
    Map.new(fields, fn {field, path} ->
      {field, merge_state_counts(states, &(&1 |> value_at(path) |> List.wrap()))}
    end)
  end

  defp activity_action_routing(states) do
    states
    |> Enum.flat_map(&Report.rows/1)
    |> Enum.filter(&Report.present_action?/1)
    |> Enum.group_by(&Map.get(&1, "required_operator_action"))
    |> Map.delete(nil)
    |> Map.delete("none")
    |> Map.new(fn {action, rows} -> {action, action_route(rows)} end)
    |> non_empty_map()
  end

  defp lifecycle_action_routing(states) do
    states
    |> Enum.flat_map(fn state ->
      state
      |> Report.lifecycle_actions()
      |> Enum.reject(&(&1 in [nil, "", "none"]))
      |> Enum.map(&{&1, state})
    end)
    |> Enum.group_by(fn {action, _state} -> action end, fn {_action, state} -> state end)
    |> Map.new(fn {action, action_states} ->
      route =
        action_states
        |> action_route()
        |> Map.put(
          "protection_categories",
          action_states
          |> Enum.flat_map(fn state ->
            [
              get_in(state, ["planned_protection_decision", "protection_category"]),
              get_in(state, ["realized_protection_decision", "protection_category"])
            ]
          end)
          |> sorted_string_values()
        )

      {action, route}
    end)
    |> non_empty_map()
  end

  defp action_route(rows) do
    %{
      "review_count" => length(rows),
      "activity_ids" => rows |> Enum.flat_map(&Report.activity_ids/1) |> sorted_string_values(),
      "timeline_ids" => rows |> Enum.flat_map(&Report.timeline_ids/1) |> sorted_string_values(),
      "status_transition_categories" => transition_categories(rows, "status_transition"),
      "approval_transition_categories" => transition_categories(rows, "approval_transition")
    }
  end

  defp transition_categories(rows, field) do
    rows
    |> Enum.map(&get_in(&1, [field, "transition_category"]))
    |> sorted_string_values()
  end

  defp non_zero_count(count) when is_integer(count) and count > 0, do: count
  defp non_zero_count(_count), do: nil

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
