defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.QualityGate.Summary do
  @moduledoc false

  @count_fields ~w(
    gate_count passed_gate_count review_gate_count analysis_gate_count blocked_gate_count
    non_passed_gate_count ready_for_import_count manifest_review_required_count
    blocked_import_count missing_import_count invalid_cadence_import_count
    operator_training_requirement_count source_readiness_report_count
    resource_availability_pressure_count
  )

  @map_fields ~w(
    readiness_level_counts import_classification_counts status_counts analysis_mode_counts
    gate_status_counts gate_classification_counts freshness_status_counts
    schema_validation_status_counts operator_training_requirement_counts import_status_counts
    cadence_import_status_counts source_summary_model_counts
    source_summary_schema_contract_counts source_artifact_type_counts
    quality_gate_row_ids_by_status quality_gate_ids_by_status
    quality_gate_row_ids_by_classification quality_gate_ids_by_classification
    resource_availability_reason_counts station_availability_reason_counts
    resource_blocking_dimension_counts blocked_contact_ids_by_blocking_dimension
    blocked_contact_ids_by_spacecraft_id blocked_contact_ids_by_status
  )

  @list_fields ~w(
    freshness_status_ids schema_validation_status_ids
    failed_schema_validation_quality_gate_row_ids schema_validation_gate_ids
    operator_training_requirement_ids required_operator_roles required_training_ids
    required_certification_ids required_qualification_ids review_only_quality_gate_row_ids
    operator_training_gate_ids import_status_ids cadence_import_status_ids passed_gate_ids
    review_required_gate_ids analysis_only_gate_ids blocked_gate_ids non_passed_gate_ids
    non_passed_quality_gate_row_ids stale_or_unknown_freshness_quality_gate_row_ids
    import_preparation_quality_gate_row_ids blocked_import_quality_gate_row_ids
    import_readiness_gate_ids resource_availability_reason_ids
    station_availability_reason_ids unavailable_resource_reason_ids
  )

  # {row id field (also the fallback summary field), quality_gate_row_ids_by_status key}
  @status_row_id_fields [
    {"review_required_quality_gate_row_ids", "review_required"},
    {"blocked_quality_gate_row_ids", "blocked"},
    {"ready_quality_gate_row_ids", "passed"},
    {"analysis_only_quality_gate_row_ids", "analysis_only"}
  ]

  def status_row_id_fields, do: @status_row_id_fields

  def pressure_fields(quality_gate_summary) do
    quality_gate_summary
    |> fields()
    |> pressure()
  end

  def summary(
        quality_gate_summary,
        summary_source,
        replay_scope,
        timeline_publication_context
      ) do
    fields = fields(quality_gate_summary)

    %{
      "model" => "artifact_only_candidate_refresh_quality_gate_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(quality_gate_summary, "quality_gate_report.v1"),
      "source_report_count" => summary_integer(quality_gate_summary, "count"),
      "source_report_row_count" => summary_integer(quality_gate_summary, "row_count"),
      "source_report_paths" => Map.get(quality_gate_summary, "paths", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_quality_gate_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> Map.merge(
      Map.new(@status_row_id_fields, fn {field, status} ->
        {field, status_row_ids(quality_gate_summary, status, field)}
      end)
    )
    |> Map.merge(timeline_publication_context)
    |> compact_map()
  end

  @doc false
  def status_row_ids(report, status, fallback_field) do
    case Map.get(report, "quality_gate_row_ids_by_status") do
      %{} = row_ids_by_status -> row_ids_by_status |> Map.get(status) |> list_value()
      _row_ids_by_status -> report |> Map.get(fallback_field) |> list_value()
    end
  end

  defp fields(quality_gate_summary) do
    Map.new(@count_fields, &{&1, summary_integer(quality_gate_summary, &1)})
    |> Map.merge(Map.new(@map_fields, &{&1, Map.get(quality_gate_summary, &1, %{})}))
    |> Map.merge(Map.new(@list_fields, &{&1, Map.get(quality_gate_summary, &1, [])}))
  end

  defp pressure(fields) do
    count = &Map.fetch!(fields, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)
    listed? = &(Map.fetch!(fields, &1) != [])

    %{
      "branch_local_review_pressure" =>
        count.("review_gate_count") > 0 or count.("blocked_gate_count") > 0 or
          Enum.any?(
            ~w(readiness_level_counts import_classification_counts status_counts
               analysis_mode_counts gate_status_counts gate_classification_counts),
            present?
          ),
      "branch_local_import_pressure" =>
        count.("manifest_review_required_count") + count.("missing_import_count") +
          count.("blocked_import_count") + count.("invalid_cadence_import_count") > 0 or
          present?.("import_status_counts") or present?.("cadence_import_status_counts"),
      "branch_local_resource_pressure" =>
        count.("resource_availability_pressure_count") > 0 or
          present?.("resource_availability_reason_counts") or
          listed?.("resource_availability_reason_ids") or
          listed?.("station_availability_reason_ids") or
          present?.("station_availability_reason_counts") or
          listed?.("unavailable_resource_reason_ids") or
          Enum.any?(
            ~w(resource_blocking_dimension_counts blocked_contact_ids_by_blocking_dimension
               blocked_contact_ids_by_spacecraft_id blocked_contact_ids_by_status),
            present?
          )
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

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
