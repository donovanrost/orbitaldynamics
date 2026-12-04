defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivitySingleState.Summary do
  @moduledoc false

  @count_fields ~w(review_required_count invalid_activity_input_count)

  # Category counts that are state evidence for the family's pressure.
  @state_evidence_map_fields ~w(
    invalid_activity_input_reason_counts transition_decision_counts import_action_counts
    planned_status_category_counts realized_status_category_counts
    planned_approval_category_counts realized_approval_category_counts
    status_transition_category_counts approval_transition_category_counts
  )

  @routing_map_fields ~w(activity_id_counts timeline_id_counts review_activity_id_counts)

  @map_fields @state_evidence_map_fields ++
                @routing_map_fields ++ ~w(required_operator_action_counts)

  # Omitted from the replay summary when empty.
  @source_summary_fields ~w(source_summary_model_counts source_summary_schema_contract_counts)

  def summary(
        state_summary,
        family,
        summary_source,
        replay_scope,
        application_boundary,
        authority_boundary
      ) do
    fields = replay_fields(state_summary)
    row_count = summary_integer(state_summary, "row_count")

    %{
      "model" => "artifact_only_candidate_refresh_#{family}_replay_summary",
      "source" => summary_source,
      "contract" => contract(state_summary),
      "source_report_count" => summary_integer(state_summary, "count"),
      "source_report_row_count" => row_count,
      "source_report_paths" => Map.get(state_summary, "paths", []),
      "trust_boundary_status" => Map.get(state_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(state_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => authority_boundary,
        "timeline_mutation" => "not_performed_by_summary",
        application_boundary => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => authority_boundary,
        "cadence_write" => "not_performed_by_summary",
        "command_execution" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(family, fields, row_count))
    |> compact_map()
  end

  def pressure_fields(state_summary, family) do
    pressure(family, replay_fields(state_summary), summary_integer(state_summary, "row_count"))
  end

  @doc """
  The copied state fields. `preserve_empty?` keeps empty source-summary counts and a nil
  action routing as they are, as the source-report fields do.
  """
  def state_fields(state_summary, preserve_empty?) do
    Map.new(@map_fields, &{&1, Map.get(state_summary, &1, %{})})
    |> Map.merge(
      Map.new(@source_summary_fields, fn field ->
        {field, state_summary |> Map.get(field, %{}) |> source_summary_counts(preserve_empty?)}
      end)
    )
    |> Map.merge(%{
      "invalid_activity_input_reasons" =>
        Map.get(state_summary, "invalid_activity_input_reasons", []),
      "action_routing" =>
        state_summary |> Map.get("action_routing", %{}) |> action_routing(preserve_empty?)
    })
  end

  def count_fields(state_summary),
    do: Map.new(@count_fields, &{&1, summary_integer(state_summary, &1)})

  def contract(summary) when map_size(summary) > 0 do
    case Map.get(summary, "contract") do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  def contract(_summary), do: nil

  def summary_integer(%{} = summary, field) do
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

  def summary_integer(_summary, _field), do: 0

  defp replay_fields(state_summary),
    do: Map.merge(state_fields(state_summary, false), count_fields(state_summary))

  defp pressure(family, fields, row_count) do
    count = &Map.fetch!(fields, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    review_action_counts =
      fields
      |> Map.fetch!("required_operator_action_counts")
      |> Enum.filter(fn {action, _count} ->
        is_binary(action) and String.starts_with?(action, "review")
      end)
      |> Map.new()

    state_evidence =
      row_count > 0 or count.("invalid_activity_input_count") > 0 or
        Enum.any?(@state_evidence_map_fields, present?)

    review =
      count.("review_required_count") > 0 or map_size(review_action_counts) > 0 or
        present?.("review_activity_id_counts")

    routing = Enum.any?(@routing_map_fields, present?) or present?.("action_routing")

    %{
      "branch_local_#{family}_pressure" => state_evidence or review or routing,
      "branch_local_#{family}_review_pressure" => review,
      "branch_local_#{family}_action_pressure" => present?.("action_routing"),
      "branch_local_#{family}_routing_pressure" => routing
    }
  end

  defp action_routing(%{} = map, _preserve_empty?), do: map
  defp action_routing(nil, true), do: nil
  defp action_routing(_map, false), do: %{}

  defp source_summary_counts(map, true), do: map
  defp source_summary_counts(map, false) when map_size(map) == 0, do: nil
  defp source_summary_counts(map, false), do: map

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
