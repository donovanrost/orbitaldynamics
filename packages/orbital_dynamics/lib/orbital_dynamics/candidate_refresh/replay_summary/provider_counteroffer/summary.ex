defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ProviderCounteroffer.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @count_fields ~w(
    reviewable_count counteroffer_cost_delta_count counteroffer_timing_shift_count
    counteroffer_start_delta_count counteroffer_end_delta_count
    counteroffer_duration_delta_count counteroffer_lock_deadline_count
    review_summary_count import_readiness_summary_count plan_impact_summary_count
  )

  @map_fields ~w(
    counteroffer_status_counts required_operator_action_counts
    counteroffer_review_status_counts counteroffer_negotiation_state_counts
    import_readiness_status_counts import_classification_counts
    provider_counteroffer_import_status_counts counteroffer_lock_deadline_status_counts
    counteroffer_ids_by_import_status counteroffer_ids_by_required_import_action
    counteroffer_ids_by_lock_deadline_status plan_impact_status_counts
  )

  @list_fields ~w(
    review_counteroffer_ids no_import_required_counteroffer_ids
    affected_station_calendar_entry_ids affected_provider_entry_ids
    impact_counteroffer_ids timing_shift_counteroffer_ids cost_delta_counteroffer_ids
  )

  def summary(counteroffer_summary, summary_source, replay_scope) do
    counts = Map.new(@count_fields, &{&1, summary_integer(counteroffer_summary, &1)})

    fields =
      Map.merge(
        Map.new(@map_fields, &{&1, Map.get(counteroffer_summary, &1, %{})}),
        Map.new(@list_fields, &{&1, Map.get(counteroffer_summary, &1, [])})
      )
      |> Map.merge(%{
        "counteroffer_cost_delta_total" =>
          numeric_value(Map.get(counteroffer_summary, "counteroffer_cost_delta_total")) || 0.0,
        "earliest_counteroffer_lock_deadline_s" =>
          numeric_value(Map.get(counteroffer_summary, "earliest_counteroffer_lock_deadline_s"))
      })

    %{
      "model" => "artifact_only_candidate_refresh_provider_counteroffer_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(counteroffer_summary, "provider_counteroffer_report.v1"),
      "source_report_count" => summary_integer(counteroffer_summary, "count"),
      "source_report_row_count" => summary_integer(counteroffer_summary, "row_count"),
      "source_report_paths" => Map.get(counteroffer_summary, "paths", []),
      "trust_boundary_status" => Map.get(counteroffer_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(counteroffer_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_provider_counteroffer_replay_summary",
        "provider_write" => "not_performed_by_summary",
        "schedule_mutation" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_provider_counteroffer_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(counts)
    |> Map.merge(pressure(fields, counts))
    |> Map.merge(fields)
    |> compact_map()
  end

  defp pressure(fields, counts) do
    count = &Map.fetch!(counts, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)
    listed? = &(length(Map.fetch!(fields, &1)) > 0)

    review =
      count.("review_summary_count") > 0 or count.("reviewable_count") > 0 or
        present?.("required_operator_action_counts") or
        present?.("counteroffer_review_status_counts") or
        present?.("counteroffer_negotiation_state_counts")

    cost = count.("counteroffer_cost_delta_count") > 0 or listed?.("cost_delta_counteroffer_ids")

    timing =
      count.("counteroffer_timing_shift_count") + count.("counteroffer_start_delta_count") +
        count.("counteroffer_end_delta_count") + count.("counteroffer_duration_delta_count") > 0 or
        listed?.("timing_shift_counteroffer_ids")

    lock =
      count.("counteroffer_lock_deadline_count") > 0 or
        is_number(Map.fetch!(fields, "earliest_counteroffer_lock_deadline_s"))

    import_readiness =
      count.("import_readiness_summary_count") > 0 or
        Enum.any?(
          ~w(import_readiness_status_counts import_classification_counts
             provider_counteroffer_import_status_counts counteroffer_ids_by_import_status
             counteroffer_ids_by_required_import_action),
          present?
        ) or listed?.("no_import_required_counteroffer_ids")

    plan_impact =
      count.("plan_impact_summary_count") > 0 or present?.("plan_impact_status_counts") or
        Enum.any?(
          ~w(affected_station_calendar_entry_ids affected_provider_entry_ids
             impact_counteroffer_ids),
          listed?
        )

    %{
      "branch_local_counteroffer_pressure" =>
        review or cost or timing or lock or import_readiness or plan_impact or
          present?.("counteroffer_status_counts"),
      "branch_local_counteroffer_review_pressure" => review,
      "branch_local_counteroffer_cost_pressure" => cost,
      "branch_local_counteroffer_timing_pressure" => timing,
      "branch_local_counteroffer_lock_pressure" => lock,
      "branch_local_counteroffer_import_readiness_pressure" => import_readiness,
      "branch_local_plan_impact_pressure" => plan_impact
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

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
