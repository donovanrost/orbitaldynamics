defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ValidationSafetyCase.Summary do
  @moduledoc false

  @count_fields ~w(
    model_accepted_count model_review_required_count model_blocked_count unknown_model_count
    readiness_review_required_count readiness_blocked_count ready_for_import_count
    quality_gate_review_count quality_gate_blocked_count schema_error_count
    schema_warning_count schema_validation_report_count schema_validation_failed_report_count
    fixture_passed_count fixture_failed_count
  )

  @map_fields ~w(
    status_counts evidence_status_counts input_contract_counts evidence_refs_by_status
    evidence_refs_by_contract
  )

  # {evidence count field (also the fallback summary field), evidence status}
  @evidence_status_fields [
    {"accepted_evidence_count", "accepted_for_use"},
    {"review_required_evidence_count", "review_required"},
    {"blocked_evidence_count", "blocked"}
  ]

  # Evidence maps in the order they are tried when counting evidence rows.
  @evidence_map_fields ~w(
    evidence_status_counts evidence_refs_by_status evidence_refs_by_contract
    input_contract_counts
  )

  def evidence_status_fields, do: @evidence_status_fields

  def pressure_fields(safety_case_summary) do
    safety_case_summary
    |> fields()
    |> pressure()
  end

  def summary(safety_case_summary, summary_source, replay_scope) do
    fields = fields(safety_case_summary)

    %{
      "model" => "artifact_only_candidate_refresh_validation_safety_case_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(
          safety_case_summary,
          "validation_safety_case_summary.v1"
        ),
      "source_report_count" => summary_integer(safety_case_summary, "count"),
      "source_report_row_count" => evidence_count(safety_case_summary, "row_count"),
      "source_report_paths" => Map.get(safety_case_summary, "paths", []),
      "trust_boundary_status" => Map.get(safety_case_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(safety_case_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_validation_safety_case_replay_summary",
        "safety_case_certification" => "not_performed_by_summary",
        "model_certification" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_validation_safety_case_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> compact_map()
  end

  @doc false
  def evidence_count(summary, fallback_field) do
    Enum.find_value(@evidence_map_fields, fn field ->
      case Map.get(summary, field) do
        %{} = map -> {:ok, evidence_map_count(field, map)}
        _map -> false
      end
    end)
    |> case do
      {:ok, count} -> count
      nil -> summary_integer(summary, fallback_field)
    end
  end

  @doc false
  def evidence_status_count(summary, status, fallback_field) do
    cond do
      is_map(Map.get(summary, "evidence_status_counts")) ->
        summary
        |> Map.get("evidence_status_counts")
        |> summary_integer(status)

      is_map(Map.get(summary, "evidence_refs_by_status")) ->
        summary
        |> Map.get("evidence_refs_by_status")
        |> Map.get(status, [])
        |> list_value()
        |> length()

      true ->
        summary_integer(summary, fallback_field)
    end
  end

  defp fields(safety_case_summary) do
    Map.new(@count_fields, &{&1, summary_integer(safety_case_summary, &1)})
    |> Map.merge(Map.new(@map_fields, &{&1, Map.get(safety_case_summary, &1, %{})}))
    |> Map.merge(
      Map.new(@evidence_status_fields, fn {field, status} ->
        {field, evidence_status_count(safety_case_summary, status, field)}
      end)
    )
  end

  defp pressure(fields) do
    count = &Map.fetch!(fields, &1)
    status_counts = Map.fetch!(fields, "status_counts")
    evidence_status_counts = Map.fetch!(fields, "evidence_status_counts")
    evidence_refs_by_status = Map.fetch!(fields, "evidence_refs_by_status")

    contract_pressure = fn token ->
      Enum.any?(Map.fetch!(fields, "input_contract_counts"), fn
        {contract, count} when is_binary(contract) ->
          String.contains?(contract, token) and summary_integer(%{"count" => count}, "count") > 0

        _entry ->
          false
      end) or
        Enum.any?(Map.fetch!(fields, "evidence_refs_by_contract"), fn
          {contract, refs} when is_binary(contract) and is_list(refs) ->
            String.contains?(contract, token) and refs != []

          _entry ->
            false
        end)
    end

    review_pressure_count =
      ~w(review_required_evidence_count blocked_evidence_count model_review_required_count
         model_blocked_count readiness_review_required_count readiness_blocked_count
         quality_gate_review_count quality_gate_blocked_count schema_error_count
         schema_warning_count schema_validation_failed_report_count fixture_failed_count)
      |> Enum.map(count)
      |> Enum.sum()

    blocking_pressure =
      count.("blocked_evidence_count") + count.("model_blocked_count") +
        count.("readiness_blocked_count") + count.("quality_gate_blocked_count") > 0 or
        summary_integer(status_counts, "blocked") > 0 or
        summary_integer(evidence_status_counts, "blocked") > 0 or
        Map.get(evidence_refs_by_status, "blocked", []) != []

    schema_pressure =
      count.("schema_error_count") + count.("schema_warning_count") +
        count.("schema_validation_failed_report_count") > 0 or contract_pressure.("schema")

    fixture_pressure = count.("fixture_failed_count") > 0 or contract_pressure.("fixture")

    review_pressure =
      review_pressure_count > 0 or blocking_pressure or schema_pressure or fixture_pressure or
        summary_integer(status_counts, "review_required") > 0 or
        summary_integer(evidence_status_counts, "review_required") > 0 or
        Map.get(evidence_refs_by_status, "review_required", []) != []

    %{
      "branch_local_review_pressure" => review_pressure,
      "branch_local_blocking_pressure" => blocking_pressure,
      "branch_local_schema_pressure" => schema_pressure,
      "branch_local_fixture_pressure" => fixture_pressure
    }
  end

  defp evidence_map_count(field, counts)
       when field in ["evidence_status_counts", "input_contract_counts"] do
    counts
    |> Map.values()
    |> Enum.map(&summary_integer(%{"count" => &1}, "count"))
    |> Enum.sum()
  end

  defp evidence_map_count(_field, refs_by_key) do
    refs_by_key
    |> Enum.flat_map(fn {_key, refs} -> list_value(refs) end)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> length()
  end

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

  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
