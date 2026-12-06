defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.Summary do
  @moduledoc """
  The summary declaration of the `timeline_lifecycle_state_summary.v1` summaries of a candidate
  refresh (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one summary and its rows.
  """

  alias __MODULE__.Report
  alias Orbital.Lineage.Aggregate

  @counts [
    "row_count",
    "planned_activity_count",
    "realized_activity_count",
    "recordable_count",
    "preserved_count",
    "review_required_count",
    "duplicate_timeline_identity_count",
    "invalid_activity_input_count"
  ]

  @id_lists [
    "recordable_timeline_ids",
    "preserved_timeline_ids",
    "review_timeline_ids",
    "review_activity_ids"
  ]

  @id_maps [
    "review_timeline_ids_by_required_operator_action",
    "review_timeline_ids_by_status_transition_category",
    "review_timeline_ids_by_approval_transition_category"
  ]

  @count_maps [
    "transition_decision_counts",
    "required_operator_action_counts",
    "import_action_counts",
    "planned_status_category_counts",
    "realized_status_category_counts",
    "planned_approval_category_counts",
    "realized_approval_category_counts",
    "status_transition_category_counts",
    "approval_transition_category_counts"
  ]

  @transition_application_provenance_counts [
    {"transition_application_provenance_helper_counts", "helper"},
    {"transition_application_provenance_category_counts", "transition_category"},
    {"transition_application_provenance_operator_action_reason_counts", "operator_action_reason"}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      prepare: &Report.with_row_fields/1,
      header: %{
        contract: {:constant, "timeline_lifecycle_state_summary.v1"},
        trust: :report,
        counts: false
      },
      steps: [
        {:fields,
         [
           {"source_summary_model_counts", :count_maps, {:token, "model"}},
           {"source_summary_schema_contract_counts", :count_maps, {:token, "schema_contract"}}
         ] ++
           for(field <- @counts, do: {field, :sum_count, field}) ++
           for(
             field <- ["invalid_activity_input_ids" | @id_lists],
             do: {field, {:or_empty, :strings}, &Map.get(&1, field, [])}
           ) ++
           for(field <- @id_maps, do: {field, :string_lists, &Map.get(&1, field, %{})}) ++
           for(field <- @count_maps, do: {field, :count_maps, &Map.get(&1, field, %{})}) ++
           for(
             {field, provenance_field} <- @transition_application_provenance_counts,
             do: {field, :count_maps, {:tokens, &provenance_values(&1, provenance_field)}}
           ) ++
           [
             {"transition_application_provenance_count", :sum_count_or_nil,
              &length(Report.transition_application_provenances(&1))}
           ]},
        {:put, "review_routing", &review_routing/1}
      ]
    }
  end

  defp provenance_values(summary, field),
    do: summary |> Report.transition_application_provenances() |> Enum.map(&Map.get(&1, field))

  # Review routes come from the summaries' action counts and timeline ids by action
  # as well as their review rows.
  defp review_routing(summaries) do
    action_counts =
      summaries
      |> Enum.map(&Map.get(&1, "required_operator_action_counts", %{}))
      |> Aggregate.count_maps()
      |> map_or_empty()
      |> Map.delete("none")

    timeline_ids_by_action =
      summaries
      |> Enum.map(&Map.get(&1, "review_timeline_ids_by_required_operator_action", %{}))
      |> Aggregate.string_lists()
      |> map_or_empty()

    rows_by_action =
      summaries
      |> Enum.flat_map(&Report.review_rows/1)
      |> Enum.group_by(&Map.get(&1, "required_operator_action"))
      |> Map.delete(nil)
      |> Map.delete("none")

    [Map.keys(action_counts), Map.keys(timeline_ids_by_action), Map.keys(rows_by_action)]
    |> List.flatten()
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn action ->
      rows = Map.get(rows_by_action, action, [])

      route =
        Orbital.Artifact.Encoding.compact_map(%{
          "review_count" => Map.get(action_counts, action, length(rows)),
          "activity_ids" => rows |> Enum.flat_map(&Report.activity_ids/1) |> sorted(),
          "timeline_ids" =>
            (Map.get(timeline_ids_by_action, action, []) ++ Enum.map(rows, & &1["timeline_id"]))
            |> sorted(),
          "status_transition_categories" => transition_categories(rows, "status_transition"),
          "approval_transition_categories" => transition_categories(rows, "approval_transition")
        })

      {action, route}
    end)
    |> non_empty_map()
  end

  defp transition_categories(rows, field) do
    rows
    |> Enum.map(&get_in(&1, [field, "transition_category"]))
    |> sorted()
  end

  defp sorted(values), do: Aggregate.strings([values]) || []

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
