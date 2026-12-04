defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineLifecycleState.Summary do
  @moduledoc false

  @count_fields ~w(
    planned_activity_count realized_activity_count recordable_count preserved_count
    review_required_count duplicate_timeline_identity_count invalid_activity_input_count
    transition_application_provenance_count
  )

  # Copied as-is, but `nil` when empty.
  @non_empty_map_fields ~w(source_summary_model_counts source_summary_schema_contract_counts)

  @evidence_map_fields ~w(
    transition_decision_counts planned_status_category_counts realized_status_category_counts
    planned_approval_category_counts realized_approval_category_counts
  )

  @provenance_map_fields ~w(
    transition_application_provenance_helper_counts
    transition_application_provenance_category_counts
    transition_application_provenance_operator_action_reason_counts
  )

  @review_map_fields ~w(
    review_timeline_ids_by_required_operator_action
    review_timeline_ids_by_status_transition_category
    review_timeline_ids_by_approval_transition_category
  )

  @map_fields @evidence_map_fields ++
                @provenance_map_fields ++
                @review_map_fields ++
                ~w(required_operator_action_counts import_action_counts
                   status_transition_category_counts approval_transition_category_counts)

  @list_fields ~w(
    invalid_activity_input_ids recordable_timeline_ids preserved_timeline_ids
    review_timeline_ids review_activity_ids
  )

  def summary(lifecycle_summary, summary_source, replay_scope) do
    row_count = summary_integer(lifecycle_summary, "row_count")
    counts = Map.new(@count_fields, &{&1, summary_integer(lifecycle_summary, &1)})

    fields =
      Map.new(@non_empty_map_fields, &{&1, non_empty_map(Map.get(lifecycle_summary, &1, %{}))})
      |> Map.merge(Map.new(@map_fields, &{&1, Map.get(lifecycle_summary, &1, %{})}))
      |> Map.merge(Map.new(@list_fields, &{&1, Map.get(lifecycle_summary, &1, [])}))
      |> Map.put(
        "review_routing",
        lifecycle_summary |> Map.get("review_routing", %{}) |> empty_map_if_nil()
      )

    %{
      "model" => "artifact_only_candidate_refresh_timeline_lifecycle_state_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(lifecycle_summary, "timeline_lifecycle_state_summary.v1"),
      "source_report_count" => summary_integer(lifecycle_summary, "count"),
      "source_report_row_count" => row_count,
      "source_report_paths" => Map.get(lifecycle_summary, "paths", []),
      "trust_boundary_status" => Map.get(lifecycle_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(lifecycle_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_lifecycle_state_replay_summary",
        "timeline_lifecycle_application" => "not_performed_by_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_lifecycle_state_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(counts)
    |> Map.merge(pressure(fields, Map.put(counts, "row_count", row_count)))
    |> Map.merge(fields)
    |> compact_map()
  end

  defp pressure(fields, counts) do
    count = &Map.fetch!(counts, &1)
    field = &Map.fetch!(fields, &1)
    present? = &(map_size(field.(&1)) > 0)
    listed? = &(field.(&1) != [])
    sum = &(&1 |> Enum.map(count) |> Enum.sum())
    decision_count = &summary_integer(field.("transition_decision_counts"), &1)

    evidence =
      sum.(~w(row_count planned_activity_count realized_activity_count)) > 0 or
        Enum.any?(@evidence_map_fields, present?) or
        count.("transition_application_provenance_count") > 0 or
        Enum.any?(@provenance_map_fields, present?)

    review =
      sum.(
        ~w(review_required_count duplicate_timeline_identity_count invalid_activity_input_count)
      ) >
        0 or
        field.("required_operator_action_counts") |> Map.delete("none") |> map_size() > 0 or
        Enum.any?(~w(review_timeline_ids review_activity_ids invalid_activity_input_ids), listed?) or
        Enum.any?(@review_map_fields ++ ["review_routing"], present?)

    recordable =
      count.("recordable_count") > 0 or
        field.("recordable_timeline_ids") not in [nil, [], %{}] or
        decision_count.("record") > 0

    preservation =
      count.("preserved_count") > 0 or
        field.("preserved_timeline_ids") not in [nil, [], %{}] or
        decision_count.("none") > 0

    %{
      "branch_local_timeline_lifecycle_state_pressure" =>
        evidence or review or recordable or preservation,
      "branch_local_lifecycle_review_pressure" => review,
      "branch_local_lifecycle_recordable_pressure" => recordable,
      "branch_local_lifecycle_preservation_pressure" => preservation
    }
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
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0

  defp empty_map_if_nil(%{} = map), do: map
  defp empty_map_if_nil(_map), do: %{}

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
