defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ModelAcceptance do
  @moduledoc false
  # Summarizes the `model_acceptance_report.v1` inputs of a candidate refresh. A report
  # with rows is counted from its rows; a compact one from its model id maps, or else
  # from the counts it declares.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      count_source_report_values: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  # The model id maps a compact report may count its models from, in order.
  @model_id_maps [
    "model_ids_by_status",
    "model_ids_by_validation_level",
    "model_ids_by_intended_use"
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed input
  # raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source_fields = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "model_acceptance_report.v1",
      "count" => length(sources),
      "trust_boundary_status" => source_report_trust_boundary_status(reports),
      "trust_boundaries" => source_report_trust_boundaries(reports)
    }

    count_fields = %{
      "row_count" =>
        sum_report_count(
          reports,
          &counted(&1, fn rows -> length(rows) end, fn summary ->
            model_count(summary, "row_count")
          end)
        ),
      "record_count" => sum_report_count(reports, &length(Map.get(&1, "records", []))),
      "intended_use_counts" => count_report_field_values(reports, "intended_use"),
      "status_counts" => count_report_field_values(reports, "status"),
      "model_count" =>
        sum_report_count(
          reports,
          &counted(&1, fn rows -> length(rows) end, fn summary ->
            model_count(summary, "model_count")
          end)
        ),
      "accepted_count" => sum_report_count(reports, &status_count(&1, "accepted")),
      "review_required_count" => sum_report_count(reports, &status_count(&1, "review_required")),
      "blocked_count" => sum_report_count(reports, &status_count(&1, "blocked")),
      "unknown_model_count" => sum_report_count(reports, &unknown_model_count/1),
      "validation_level_counts" =>
        reports |> Enum.map(&validation_level_counts/1) |> merge_count_maps()
    }

    model_id_fields = %{
      "model_ids_by_status" =>
        merge_model_ids(reports, "model_ids_by_status", fn _report, row -> status(row) end),
      "model_ids_by_validation_level" =>
        merge_model_ids(reports, "model_ids_by_validation_level", fn _report, row ->
          validation_level(row)
        end),
      "model_ids_by_intended_use" =>
        merge_model_ids(reports, "model_ids_by_intended_use", fn report, _row ->
          Map.get(report, "intended_use") || "unknown"
        end)
    }

    source_fields
    |> Map.merge(count_fields)
    |> Map.merge(model_id_fields)
    |> compact_map()
  end

  ## Counts

  defp status_count(report, status) do
    counted(report, fn rows -> Enum.count(rows, &(status(&1) == status)) end, fn summary ->
      case model_id_group_count(summary, "model_ids_by_status", status) do
        {:ok, count} -> count
        :error -> declared_count(summary, "#{status}_count")
      end
    end)
  end

  defp unknown_model_count(report) do
    counted(
      report,
      fn rows -> Enum.count(rows, &(validation_level(&1) == "unknown")) end,
      fn summary ->
        case model_id_group_count(summary, "model_ids_by_validation_level", "unknown") do
          {:ok, count} -> count
          :error -> declared_count(summary, "unknown_model_count")
        end
      end
    )
  end

  defp validation_level_counts(report) do
    counted(
      report,
      fn rows -> rows |> Enum.map(&validation_level/1) |> count_source_report_values() end,
      fn summary ->
        case Map.get(summary, "model_ids_by_validation_level") do
          %{} = model_id_map ->
            model_id_map
            |> Enum.map(fn {key, values} -> {to_string(key), length(list_values(values))} end)
            |> Enum.reject(fn {_key, count} -> count == 0 end)
            |> Map.new()

          _model_id_map ->
            case Map.get(summary, "validation_level_counts") do
              %{} = counts -> counts
              _counts -> %{}
            end
        end
      end
    )
  end

  # Counts the report's rows, or else its compact summary when it has none.
  defp counted(report, row_count, compact_count) do
    case rows(report) do
      [] -> compact_count.(report)
      rows -> row_count.(rows)
    end
  end

  # Unique model ids in the first model id map the summary has, or else its declared
  # count of the field.
  defp model_count(summary, field) do
    @model_id_maps
    |> Enum.find_value(:error, fn map_field ->
      case Map.get(summary, map_field) do
        %{} = model_id_map ->
          {:ok,
           model_id_map
           |> Enum.flat_map(fn {_key, values} -> list_values(values) end)
           |> Enum.reject(&(&1 in [nil, ""]))
           |> Enum.map(&to_string/1)
           |> Enum.uniq()
           |> length()}

        _model_id_map ->
          false
      end
    end)
    |> case do
      {:ok, count} -> count
      :error -> declared_count(summary, field)
    end
  end

  defp model_id_group_count(summary, field, group) do
    case Map.get(summary, field) do
      %{} = model_id_map -> {:ok, model_id_map |> Map.get(group, []) |> list_values() |> length()}
      _model_id_map -> :error
    end
  end

  defp declared_count(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(value) do
          {count, ""} -> count
          _error -> 0
        end

      _value ->
        0
    end
  end

  ## Model ids

  defp merge_model_ids(reports, model_id_map_field, group_fun) do
    reports
    |> Enum.map(fn report ->
      case rows(report) do
        [] ->
          case Map.get(report, model_id_map_field) do
            %{} = model_id_map -> model_id_map
            _model_id_map -> %{}
          end

        rows ->
          rows
          |> Enum.group_by(
            &to_string(group_fun.(report, &1)),
            &(Map.get(&1, "model_id") || Map.get(&1, "id"))
          )
          |> Map.new(fn {key, values} ->
            {key,
             values |> Enum.reject(&(&1 in [nil, ""])) |> Enum.map(&to_string/1) |> Enum.uniq()}
          end)
      end
    end)
    |> merge_string_list_maps()
  end

  defp rows(report), do: report |> Map.get("rows", []) |> Enum.map(&EncodedValue.stringify_keys/1)

  defp status(row), do: Map.get(row, "status") || "unknown"
  defp validation_level(row), do: Map.get(row, "validation_level") || "unknown"

  defp list_values(values) when is_list(values), do: values
  defp list_values(_values), do: []
end
