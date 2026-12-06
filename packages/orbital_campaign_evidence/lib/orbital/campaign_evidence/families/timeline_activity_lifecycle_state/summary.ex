defmodule Orbital.CampaignEvidence.Families.TimelineActivityLifecycleState.Summary do
  @moduledoc """
  The summary declaration of the timeline activity lifecycle state inputs of a candidate refresh
  (see `Orbital.Lineage.Summary`). A lifecycle state is always read as one row, with the reader
  of `Families.TimelineActivityState.Summary.Report`.
  """

  alias Orbital.CampaignEvidence.Families.TimelineActivityState
  alias Orbital.CampaignEvidence.Families.TimelineActivityState.Summary.Report

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [sorted_string_values: 1]

  # Lifecycle state values counted by value: {summary field, state path}.
  @value_counts [
    {"import_action_counts", ["import_action"]},
    {"planned_status_category_counts", ["planned_status_category"]},
    {"realized_status_category_counts", ["realized_status_category"]},
    {"planned_approval_category_counts", ["planned_approval_category"]},
    {"realized_approval_category_counts", ["realized_approval_category"]},
    {"transition_decision_counts", ["transition_decision"]},
    {"status_transition_decision_counts", ["status_transition_decision"]},
    {"approval_transition_decision_counts", ["approval_transition_decision"]},
    {"status_transition_category_counts", ["status_transition", "transition_category"]},
    {"approval_transition_category_counts", ["approval_transition", "transition_category"]}
  ]

  @protection_counts [
    {"protection_decision_counts", "protection_decision"},
    {"protection_category_counts", "protection_category"}
  ]

  @provenance_counts [
    {"transition_application_provenance_helper_counts", "helper"},
    {"transition_application_provenance_category_counts", "transition_category"},
    {"transition_application_provenance_operator_action_reason_counts", "operator_action_reason"}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{contract: {:constant, nil}, trust: :report, counts: false},
      steps: [
        {:put, "contract",
         &Orbital.CampaignEvidence.Families.TimelineActivityState.Summary.contract/1},
        {:put, "row_count", &length/1},
        {:fields,
         [
           {"source_summary_model_counts", :count_maps, {:token, "model"}},
           {"source_summary_schema_contract_counts", :count_maps, {:token, "schema_contract"}},
           {"review_required_count", :sum_count,
            &if(Report.lifecycle_review_required?(&1), do: 1, else: 0)},
           {"required_operator_action_counts", :count_maps,
            {:tokens, &Report.lifecycle_actions/1}},
           {"invalid_activity_input_count", :sum_count, &Report.invalid_activity_input_count/1},
           {"invalid_activity_input_reason_counts", :count_maps,
            {:tokens, &Report.invalid_activity_input_reasons/1}},
           {"invalid_activity_input_reasons", :strings, &Report.invalid_activity_input_reasons/1},
           {"activity_id_counts", :count_maps, {:tokens, &Report.activity_ids/1}},
           {"timeline_id_counts", :count_maps, {:tokens, &Report.timeline_ids/1}},
           {"review_activity_id_counts", :count_maps, {:tokens, &review_activity_ids/1}},
           {"transition_application_provenance_count", :sum_count_or_nil,
            &length(Report.transition_application_provenance(&1))}
         ] ++
           for(
             {field, path} <- @value_counts,
             do: {field, :count_maps, {:tokens, &(&1 |> get_in(path) |> List.wrap())}}
           ) ++
           for(
             {field, decision_field} <- @protection_counts,
             do: {field, :count_maps, {:tokens, &protection_values(&1, decision_field)}}
           ) ++
           for(
             {field, provenance_field} <- @provenance_counts,
             do:
               {field, :count_maps,
                {:tokens,
                 &(&1
                   |> Report.transition_application_provenance()
                   |> Enum.map(fn entry -> Map.get(entry, provenance_field) end))}}
           )},
        {:put, "action_routing", &action_routing/1}
      ]
    }
  end

  defp review_activity_ids(state),
    do: if(Report.lifecycle_review_required?(state), do: Report.activity_ids(state), else: [])

  defp protection_values(state, field) do
    [
      get_in(state, ["planned_protection_decision", field]),
      get_in(state, ["realized_protection_decision", field])
    ]
  end

  defp action_routing(states) do
    states
    |> Enum.flat_map(fn state ->
      state
      |> Report.lifecycle_actions()
      |> Enum.reject(&(&1 in [nil, "", "none"]))
      |> Enum.map(&{&1, state})
    end)
    |> Enum.group_by(fn {action, _state} -> action end, fn {_action, state} -> state end)
    |> Map.new(fn {action, action_states} ->
      protection_categories =
        action_states
        |> Enum.flat_map(&protection_values(&1, "protection_category"))
        |> sorted_string_values()

      {action,
       action_states
       |> Orbital.CampaignEvidence.Families.TimelineActivityState.Summary.action_route()
       |> Map.put("protection_categories", protection_categories)}
    end)
    |> case do
      routes when map_size(routes) == 0 -> nil
      routes -> routes
    end
  end
end
