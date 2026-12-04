defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ModelAcceptance.Summary do
  @moduledoc false

  @model_id_map_fields ~w(model_ids_by_status model_ids_by_validation_level model_ids_by_intended_use)

  # Count maps and model id maps copied as-is, defaulting to `%{}`.
  @map_fields ~w(intended_use_counts status_counts) ++ @model_id_map_fields

  def pressure_fields(model_acceptance_summary) do
    status_counts = Map.get(model_acceptance_summary, "status_counts", %{})
    validation_level_counts = validation_level_counts(model_acceptance_summary)
    model_ids_by_status = Map.get(model_acceptance_summary, "model_ids_by_status", %{})

    model_ids_by_validation_level =
      Map.get(model_acceptance_summary, "model_ids_by_validation_level", %{})

    blocking_pressure =
      status_count(model_acceptance_summary, "blocked") > 0 or
        summary_integer(status_counts, "blocked") > 0 or
        Map.get(model_ids_by_status, "blocked", []) != []

    unknown_model_pressure =
      validation_level_count(model_acceptance_summary, "unknown") > 0 or
        summary_integer(validation_level_counts, "unknown") > 0 or
        Map.get(model_ids_by_validation_level, "unknown", []) != []

    review_pressure =
      status_count(model_acceptance_summary, "review_required") > 0 or blocking_pressure or
        unknown_model_pressure or summary_integer(status_counts, "review_required") > 0 or
        Map.get(model_ids_by_status, "review_required", []) != []

    %{
      "branch_local_review_pressure" => review_pressure,
      "branch_local_blocking_pressure" => blocking_pressure,
      "branch_local_unknown_model_pressure" => unknown_model_pressure
    }
  end

  def summary(model_acceptance_summary, summary_source, replay_scope) do
    %{
      "model" => "artifact_only_candidate_refresh_model_acceptance_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(model_acceptance_summary, "model_acceptance_report.v1"),
      "source_report_count" => summary_integer(model_acceptance_summary, "count"),
      "source_report_row_count" => count(model_acceptance_summary, "row_count"),
      "source_report_record_count" => summary_integer(model_acceptance_summary, "record_count"),
      "source_report_paths" => Map.get(model_acceptance_summary, "paths", []),
      "model_count" => count(model_acceptance_summary, "model_count"),
      "accepted_count" => status_count(model_acceptance_summary, "accepted"),
      "review_required_count" => status_count(model_acceptance_summary, "review_required"),
      "blocked_count" => status_count(model_acceptance_summary, "blocked"),
      "unknown_model_count" => validation_level_count(model_acceptance_summary, "unknown"),
      "validation_level_counts" => validation_level_counts(model_acceptance_summary),
      "trust_boundary_status" => Map.get(model_acceptance_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(model_acceptance_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_model_acceptance_replay_summary",
        "model_certification" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_model_acceptance_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(Map.new(@map_fields, &{&1, Map.get(model_acceptance_summary, &1, %{})}))
    |> Map.merge(pressure_fields(model_acceptance_summary))
    |> compact_map()
  end

  # The distinct model ids across the model id maps when any is present, else `field`.
  defp count(summary, field) do
    case Enum.find(@model_id_map_fields, &is_map(Map.get(summary, &1))) do
      nil -> summary_integer(summary, field)
      model_id_map_field -> summary |> Map.fetch!(model_id_map_field) |> model_count()
    end
  end

  defp status_count(summary, status) do
    case Map.get(summary, "model_ids_by_status") do
      %{} = model_ids_by_status -> model_ids_by_status |> Map.get(status, []) |> list_length()
      _model_ids_by_status -> summary_integer(summary, "#{status}_count")
    end
  end

  defp validation_level_count(summary, validation_level) do
    case Map.get(summary, "model_ids_by_validation_level") do
      %{} = model_ids -> model_ids |> Map.get(validation_level, []) |> list_length()
      _model_ids -> summary_integer(summary, "unknown_model_count")
    end
  end

  defp validation_level_counts(summary) do
    case Map.get(summary, "model_ids_by_validation_level") do
      %{} = model_ids ->
        model_ids
        |> Enum.map(fn {key, values} -> {to_string(key), list_length(values)} end)
        |> Enum.reject(fn {_key, count} -> count == 0 end)
        |> Map.new()

      _model_ids ->
        case Map.get(summary, "validation_level_counts") do
          %{} = counts -> counts
          _counts -> %{}
        end
    end
  end

  defp model_count(model_id_map) do
    model_id_map
    |> Enum.flat_map(fn {_key, values} -> list_value(values) end)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> length()
  end

  defp list_length(values), do: values |> list_value() |> length()

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []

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

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
