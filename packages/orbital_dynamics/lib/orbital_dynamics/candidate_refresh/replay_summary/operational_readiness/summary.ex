defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.OperationalReadiness.Summary do
  @moduledoc false

  @count_fields ~w(
    import_eligible_count import_ineligible_count handoff_only_count execution_allowed_count
    execution_denied_count cadence_write_allowed_count cadence_write_denied_count
    operator_authority_granted_count operator_authority_denied_count gate_count
    passed_gate_count review_gate_count analysis_gate_count blocked_gate_count
    non_passed_gate_count ready_for_import_count manifest_review_required_count
    blocked_import_count missing_import_count invalid_cadence_import_count
    review_required_count current_freshness_count stale_freshness_count
    unknown_freshness_count schema_validation_pass_count schema_validation_fail_count
    schema_validation_error_count schema_validation_warning_count
    schema_validation_remediation_count adapter_trust_boundary_missing_count
    adapter_trust_boundary_untrusted_count resource_availability_pressure_count
  )

  @map_fields ~w(
    readiness_level_counts import_classification_counts status_counts
    execution_boundary_counts analysis_mode_source_counts analysis_mode_counts
    freshness_status_counts schema_validation_status_counts import_status_counts
    cadence_import_status_counts adapter_boundary_status_counts
    resource_availability_reason_counts station_availability_reason_counts
    resource_blocking_dimension_counts review_type_counts import_action_counts
    source_review_type_counts
  )

  @list_fields ~w(
    resource_availability_reason_ids station_availability_reason_ids
    unavailable_resource_reason_ids
  )

  # Copied without a default.
  @optional_fields ~w(
    gate_status_counts gate_classification_counts gate_ids_by_status
    gate_ids_by_classification passed_gate_ids review_required_gate_ids
    analysis_only_gate_ids blocked_gate_ids non_passed_gate_ids
  )

  def pressure_fields(readiness_summary) do
    readiness_summary |> fields() |> pressure()
  end

  def summary(readiness_summary, summary_source, replay_scope, timeline_publication_context) do
    fields = fields(readiness_summary)

    %{
      "model" => "artifact_only_candidate_refresh_operational_readiness_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(readiness_summary, "operational_readiness_report.v1"),
      "source_report_count" => summary_integer(readiness_summary, "count"),
      "source_report_row_count" => summary_integer(readiness_summary, "row_count"),
      "source_report_paths" => Map.get(readiness_summary, "paths", []),
      "trust_boundary_status" => Map.get(readiness_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(readiness_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_operational_readiness_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(pressure(fields))
    |> Map.merge(fields)
    |> Map.merge(timeline_publication_context)
    |> compact_map()
  end

  defp fields(readiness_summary) do
    Map.new(@count_fields, &{&1, summary_integer(readiness_summary, &1)})
    |> Map.merge(Map.new(@map_fields, &{&1, Map.get(readiness_summary, &1, %{})}))
    |> Map.merge(Map.new(@list_fields, &{&1, Map.get(readiness_summary, &1, [])}))
    |> Map.merge(Map.new(@optional_fields, &{&1, Map.get(readiness_summary, &1)}))
  end

  defp pressure(fields) do
    field = &Map.fetch!(fields, &1)
    positive? = &(field.(&1) > 0)
    present? = &(map_size(field.(&1)) > 0)
    listed? = &(field.(&1) != [])
    sum = &(&1 |> Enum.map(field) |> Enum.sum())

    resource =
      positive?.("resource_availability_pressure_count") or
        present?.("resource_availability_reason_counts") or
        listed?.("resource_availability_reason_ids") or
        listed?.("station_availability_reason_ids") or
        present?.("station_availability_reason_counts") or
        listed?.("unavailable_resource_reason_ids") or
        present?.("resource_blocking_dimension_counts")

    review =
      Enum.any?(~w(review_gate_count blocked_gate_count review_required_count), positive?) or
        Enum.any?(~w(review_type_counts source_review_type_counts), present?) or
        Enum.any?(
          ~w(gate_status_counts gate_classification_counts gate_ids_by_status
             gate_ids_by_classification),
          &(is_map(field.(&1)) and map_size(field.(&1)) > 0)
        ) or
        Enum.any?(
          ~w(review_required_gate_ids blocked_gate_ids non_passed_gate_ids),
          &(List.wrap(field.(&1)) != [])
        ) or positive?.("non_passed_gate_count")

    import =
      sum.(~w(manifest_review_required_count missing_import_count blocked_import_count
           invalid_cadence_import_count import_ineligible_count)) > 0 or
        present?.("import_action_counts")

    execution_boundary =
      Enum.any?(~w(execution_boundary_counts analysis_mode_source_counts), present?) or
        sum.(~w(handoff_only_count execution_denied_count cadence_write_denied_count
             operator_authority_denied_count)) > 0

    %{
      "branch_local_review_pressure" => review,
      "branch_local_import_pressure" => import,
      "branch_local_execution_boundary_pressure" => execution_boundary,
      "branch_local_resource_pressure" => resource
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
        case Integer.parse(value) do
          {parsed, ""} -> parsed
          _other -> 0
        end

      _other ->
        0
    end
  end

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
