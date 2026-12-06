defmodule Orbital.CampaignEvidence.Families.ModelAcceptance.Summary do
  @moduledoc """
  The summary declaration of the `model_acceptance_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). A report with rows is counted from its rows; a compact one from its
  model id maps, or else from the counts it declares.
  """

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1]

  # The model id maps a compact report may count its models from, in order.
  @model_id_maps ~w(model_ids_by_status model_ids_by_validation_level model_ids_by_intended_use)

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "model_acceptance_report.v1"},
        trust: :report,
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &counted(&1, "row_count")},
           {"record_count", :sum_count, &length(Map.get(&1, "records", []))},
           {"intended_use_counts", :count_maps, {:token, "intended_use"}},
           {"status_counts", :count_maps, {:token, "status"}},
           {"model_count", :sum_count, &counted(&1, "model_count")},
           {"accepted_count", :sum_count, &status_count(&1, "accepted")},
           {"review_required_count", :sum_count, &status_count(&1, "review_required")},
           {"blocked_count", :sum_count, &status_count(&1, "blocked")},
           {"unknown_model_count", :sum_count, &unknown_model_count/1},
           {"validation_level_counts", :count_maps, &validation_level_counts/1},
           {"model_ids_by_status", :string_lists,
            &model_ids(&1, "model_ids_by_status", fn _report, row -> status(row) end)},
           {"model_ids_by_validation_level", :string_lists,
            &model_ids(&1, "model_ids_by_validation_level", fn _report, row ->
              validation_level(row)
            end)},
           {"model_ids_by_intended_use", :string_lists,
            &model_ids(&1, "model_ids_by_intended_use", fn report, _row ->
              Map.get(report, "intended_use") || "unknown"
            end)}
         ]}
      ]
    }
  end

  # The report's rows counted, or else its compact summary when it has none.
  defp counted(report, declared_field) do
    case rows(report) do
      [] -> model_count(report, declared_field)
      rows -> length(rows)
    end
  end

  defp status_count(report, status) do
    case rows(report) do
      [] ->
        case model_id_group_count(report, "model_ids_by_status", status) do
          {:ok, count} -> count
          :error -> declared_count(report, "#{status}_count")
        end

      rows ->
        Enum.count(rows, &(status(&1) == status))
    end
  end

  defp unknown_model_count(report) do
    case rows(report) do
      [] ->
        case model_id_group_count(report, "model_ids_by_validation_level", "unknown") do
          {:ok, count} -> count
          :error -> declared_count(report, "unknown_model_count")
        end

      rows ->
        Enum.count(rows, &(validation_level(&1) == "unknown"))
    end
  end

  defp validation_level_counts(report) do
    case rows(report) do
      [] -> compact_validation_level_counts(report)
      rows -> rows |> Enum.map(&validation_level/1) |> count_source_report_values()
    end
  end

  defp compact_validation_level_counts(report) do
    case Map.get(report, "model_ids_by_validation_level") do
      %{} = model_id_map ->
        model_id_map
        |> Enum.map(fn {key, values} -> {to_string(key), length(list_values(values))} end)
        |> Enum.reject(fn {_key, count} -> count == 0 end)
        |> Map.new()

      _model_id_map ->
        case Map.get(report, "validation_level_counts") do
          %{} = counts -> counts
          _counts -> %{}
        end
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
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      value when is_binary(value) -> parse_count(value)
      _value -> 0
    end
  end

  defp parse_count(value) do
    case Integer.parse(value) do
      {count, ""} -> count
      _error -> 0
    end
  end

  # The model ids per group: from the rows, or else the report's own model id map.
  defp model_ids(report, model_id_map_field, group_fun) do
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
  end

  defp rows(report), do: report |> Map.get("rows", []) |> Enum.map(&EncodedValue.stringify_keys/1)

  defp status(row), do: Map.get(row, "status") || "unknown"
  defp validation_level(row), do: Map.get(row, "validation_level") || "unknown"

  defp list_values(values) when is_list(values), do: values
  defp list_values(_values), do: []
end
