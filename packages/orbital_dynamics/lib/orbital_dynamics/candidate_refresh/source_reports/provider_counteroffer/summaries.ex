defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ProviderCounteroffer.Summaries do
  @moduledoc false

  # provider_counteroffer_report.v1 reports rebuilt from artifact-only provider
  # counteroffer review, import readiness and plan impact summaries. Counts come
  # from the summary's rows, falling back to the summary's own counts.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, count_values: 1, numeric_report_count: 2, sorted_string_values: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.Collection,
    only: [field: 2, maybe_put: 3, normalized_token: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @summaries [
    {:review, "provider_counteroffer_review_summary.v1",
     "artifact_only_provider_counteroffer_review_summary", :review_rows},
    {:import_readiness, "provider_counteroffer_import_readiness_summary.v1",
     "artifact_only_provider_counteroffer_import_readiness_summary", :import_readiness_rows},
    {:plan_impact, "provider_counteroffer_plan_impact_summary.v1",
     "artifact_only_provider_counteroffer_plan_impact_summary", :impact_rows}
  ]

  @timing_shift_fields [
    "provider_counteroffer_start_delta_s",
    "provider_counteroffer_end_delta_s",
    "provider_counteroffer_duration_delta_s"
  ]

  @plan_impact_id_fields [
    "affected_station_calendar_entry_ids",
    "affected_provider_entry_ids",
    "impact_counteroffer_ids",
    "timing_shift_counteroffer_ids",
    "cost_delta_counteroffer_ids"
  ]

  @doc "The report rebuilt from `summary` when it is a known counteroffer summary, else nil."
  def report(summary) do
    case Enum.find(@summaries, &summary?(summary, &1)) do
      {kind, _contract, _model, rows_field} ->
        kind
        |> report(summary, rows(summary, Atom.to_string(rows_field)))
        |> maybe_put("provenance", Map.get(summary, "provenance"))
        |> compact_map()

      nil ->
        nil
    end
  end

  defp summary?(%{} = summary, {_kind, contract, model, rows_field}) do
    field(summary, :schema_contract) in [nil, contract] and field(summary, :model) == model and
      is_list(field(summary, rows_field))
  end

  defp summary?(_summary, _summary_kind), do: false

  defp rows(summary, rows_field) do
    summary
    |> Map.get(rows_field, [])
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Collection.encode(&1, :lists))
  end

  defp report(:review, summary, rows) do
    summary
    |> base_fields(rows, "preserved_provider_counteroffer_review_summary")
    |> Map.merge(%{
      "counteroffer_status_counts" =>
        Map.get(summary, "counteroffer_status_counts") ||
          count_rows(rows, "provider_counteroffer_status"),
      "counteroffer_review_status" => Map.get(summary, "counteroffer_review_status"),
      "counteroffer_review_status_counts" =>
        count_values([Map.get(summary, "counteroffer_review_status")]),
      "counteroffer_negotiation_state_counts" =>
        Map.get(summary, "counteroffer_negotiation_state_counts") ||
          count_rows(rows, "provider_counteroffer_negotiation_state"),
      "required_operator_action_counts" => count_rows(rows, "required_operator_action"),
      "review_summary_count" => 1,
      "counteroffer_lock_deadline_status_counts" =>
        Map.get(summary, "counteroffer_lock_deadline_status_counts") ||
          count_rows(rows, "provider_counteroffer_lock_deadline_status"),
      "counteroffer_ids_by_lock_deadline_status" =>
        summary
        |> Map.get("counteroffer_ids_by_lock_deadline_status")
        |> map_value_lists(),
      "review_counteroffer_ids" =>
        sorted_string_values(Map.get(summary, "review_counteroffer_ids", [])),
      "assumptions" => Map.get(summary, "assumptions")
    })
  end

  defp report(:plan_impact, summary, rows) do
    summary
    |> base_fields(rows, "preserved_provider_counteroffer_plan_impact_summary")
    |> Map.merge(%{
      "counteroffer_status_counts" => count_rows(rows, "provider_counteroffer_status"),
      "required_operator_action_counts" => count_rows(rows, "required_operator_action"),
      "plan_impact_status" => Map.get(summary, "plan_impact_status")
    })
    |> Map.merge(
      Map.new(@plan_impact_id_fields, &{&1, sorted_string_values(Map.get(summary, &1, []))})
    )
  end

  defp report(:import_readiness, summary, rows) do
    %{
      "schema_contract" => "provider_counteroffer_report.v1",
      "model" => "preserved_provider_counteroffer_import_readiness_summary",
      "source" => Map.get(summary, "source"),
      "source_summary_model" => Map.get(summary, "model"),
      "source_summary_schema_contract" => Map.get(summary, "schema_contract"),
      "source_artifact_type" => Map.get(summary, "source_artifact_type"),
      "source_counteroffer_artifact_type" =>
        Map.get(summary, "source_counteroffer_artifact_type"),
      "source_artifact_id" => Map.get(summary, "source_artifact_id"),
      "import_readiness_summary_count" => 1,
      "import_readiness_status" => Map.get(summary, "import_readiness_status"),
      "import_classification" => Map.get(summary, "import_classification"),
      "assumptions" => Map.get(summary, "assumptions")
    }
    |> Map.merge(
      %{
        "rows" => rows,
        "counteroffer_count" => counteroffer_count(summary, rows),
        "reviewable_count" => reviewable_count(summary, rows),
        "counteroffer_cost_delta_count" => counteroffer_cost_delta_count(summary, rows),
        "counteroffer_cost_delta_total" => row_counteroffer_cost_delta_total(summary, rows),
        "timing_shift_counteroffer_count" => timing_shift_counteroffer_count(summary, rows),
        "counteroffer_lock_deadline_count" =>
          numeric_value_count(rows, "provider_counteroffer_lock_deadline_s"),
        "earliest_counteroffer_lock_deadline_s" =>
          numeric_value_min(rows, "provider_counteroffer_lock_deadline_s"),
        "counteroffer_status_counts" => count_rows(rows, "provider_counteroffer_status"),
        "required_operator_action_counts" => count_rows(rows, "required_operator_action")
      }
      |> Map.merge(import_readiness_status_fields(summary, rows))
    )
  end

  defp base_fields(summary, rows, model) do
    %{
      "schema_contract" => "provider_counteroffer_report.v1",
      "model" => model,
      "source" => Map.get(summary, "source"),
      "source_summary_model" => Map.get(summary, "model"),
      "source_summary_schema_contract" => Map.get(summary, "schema_contract"),
      "source_artifact_type" => Map.get(summary, "source_artifact_type"),
      "source_counteroffer_artifact_type" =>
        Map.get(summary, "source_counteroffer_artifact_type"),
      "source_artifact_id" => Map.get(summary, "source_artifact_id"),
      "trust_boundary" => Map.get(summary, "trust_boundary"),
      "rows" => rows,
      "counteroffer_count" => counteroffer_count(summary, rows),
      "reviewable_count" => reviewable_count(summary, rows),
      "counteroffer_cost_delta_count" => counteroffer_cost_delta_count(summary, rows),
      "counteroffer_cost_delta_total" =>
        ValueEncoding.numeric_value(Map.get(summary, "counteroffer_cost_delta_total")) ||
          numeric_value_sum(rows, "provider_counteroffer_cost_delta"),
      "timing_shift_counteroffer_count" => timing_shift_counteroffer_count(summary, rows),
      "counteroffer_lock_deadline_count" =>
        numeric_value_count(rows, "provider_counteroffer_lock_deadline_s"),
      "earliest_counteroffer_lock_deadline_s" =>
        numeric_value_min(rows, "provider_counteroffer_lock_deadline_s")
    }
  end

  defp import_readiness_status_fields(summary, rows) do
    %{
      "import_readiness_status_counts" =>
        status_counts(summary, rows, "import_readiness_status", &import_readiness_status/1),
      "import_classification_counts" =>
        status_counts(summary, rows, "import_classification", &import_classification/1),
      "provider_counteroffer_import_status_counts" =>
        row_counts_or_summary_counts(
          summary,
          rows,
          "provider_counteroffer_import_status_counts",
          "provider_counteroffer_import_status"
        ),
      "counteroffer_lock_deadline_status_counts" =>
        row_counts_or_summary_counts(
          summary,
          rows,
          "counteroffer_lock_deadline_status_counts",
          "provider_counteroffer_lock_deadline_status"
        ),
      "counteroffer_ids_by_import_status" =>
        row_ids_or_summary_ids(
          summary,
          rows,
          "counteroffer_ids_by_import_status",
          "provider_counteroffer_import_status"
        ),
      "counteroffer_ids_by_required_import_action" =>
        row_ids_or_summary_ids(
          summary,
          rows,
          "counteroffer_ids_by_required_import_action",
          "required_operator_action"
        ),
      "counteroffer_ids_by_lock_deadline_status" =>
        row_ids_or_summary_ids(
          summary,
          rows,
          "counteroffer_ids_by_lock_deadline_status",
          "provider_counteroffer_lock_deadline_status"
        ),
      "review_counteroffer_ids" =>
        row_or_summary_ids(summary, rows, "review_counteroffer_ids", &review_required?/1),
      "no_import_required_counteroffer_ids" =>
        row_or_summary_ids(summary, rows, "no_import_required_counteroffer_ids", &import_ready?/1)
    }
  end

  # -- counts, falling back to the summary's -----------------------------------

  defp counteroffer_count(summary, rows), do: summary_count(summary, "counteroffer_count", rows)

  defp reviewable_count(summary, rows),
    do: summary_count(summary, "reviewable_count", Enum.count(rows, &(&1["reviewable"] == true)))

  defp counteroffer_cost_delta_count(summary, rows) do
    summary_count(
      summary,
      "counteroffer_cost_delta_count",
      numeric_value_count(rows, "provider_counteroffer_cost_delta")
    )
  end

  defp row_counteroffer_cost_delta_total(summary, []),
    do: ValueEncoding.numeric_value(Map.get(summary, "counteroffer_cost_delta_total")) || 0.0

  defp row_counteroffer_cost_delta_total(_summary, rows),
    do: numeric_value_sum(rows, "provider_counteroffer_cost_delta")

  defp timing_shift_counteroffer_count(summary, rows) do
    timing_shift_rows =
      Enum.filter(rows, fn row ->
        Enum.any?(@timing_shift_fields, fn field ->
          case ValueEncoding.numeric_value(Map.get(row, field)) do
            nil -> false
            value -> value != 0.0
          end
        end)
      end)

    summary_count(summary, "timing_shift_counteroffer_count", timing_shift_rows)
  end

  defp summary_count(summary, field, rows_or_count) do
    case numeric_report_count(summary, field) do
      0 when is_list(rows_or_count) -> length(rows_or_count)
      0 when is_integer(rows_or_count) -> rows_or_count
      count -> count
    end
  end

  defp status_counts(summary, [], summary_field, _row_status),
    do: count_values([Map.get(summary, summary_field)])

  defp status_counts(_summary, rows, _summary_field, row_status),
    do: rows |> Enum.map(row_status) |> count_values()

  defp row_counts_or_summary_counts(summary, [], summary_field, _row_field),
    do: Map.get(summary, summary_field)

  defp row_counts_or_summary_counts(_summary, rows, _summary_field, row_field),
    do: count_rows(rows, row_field)

  defp row_ids_or_summary_ids(summary, [], summary_field, _row_field),
    do: summary |> Map.get(summary_field) |> map_value_lists()

  defp row_ids_or_summary_ids(_summary, rows, _summary_field, row_field),
    do: row_ids_by_field(rows, row_field)

  defp row_or_summary_ids(summary, [], summary_field, _row?),
    do: sorted_string_values(Map.get(summary, summary_field, []))

  defp row_or_summary_ids(_summary, rows, _summary_field, row?) do
    rows
    |> Enum.filter(row?)
    |> Enum.map(&Map.get(&1, "provider_counteroffer_id"))
    |> sorted_string_values()
  end

  # -- row values ---------------------------------------------------------------

  defp numeric_values(rows, field) do
    rows
    |> Enum.map(&(Map.get(&1, field) |> ValueEncoding.numeric_value()))
    |> Enum.reject(&is_nil/1)
  end

  defp numeric_value_count(rows, field), do: rows |> numeric_values(field) |> length()
  defp numeric_value_sum(rows, field), do: rows |> numeric_values(field) |> Enum.sum()

  defp numeric_value_min(rows, field),
    do: rows |> numeric_values(field) |> Enum.min(fn -> nil end)

  defp count_rows(rows, field) do
    rows
    |> Enum.map(&normalized_token(Map.get(&1, field)))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> non_empty_map()
  end

  defp row_ids_by_field(rows, row_field) do
    rows
    |> Enum.flat_map(fn row ->
      status = normalized_token(Map.get(row, row_field))
      counteroffer_id = ValueEncoding.stable_id_or_nil(Map.get(row, "provider_counteroffer_id"))

      if status in [nil, ""] or counteroffer_id in [nil, ""] do
        []
      else
        [{status, counteroffer_id}]
      end
    end)
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_non_empty_values(values)} end)
    |> non_empty_map()
  end

  defp sorted_non_empty_values(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  defp map_value_lists(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_string_values(List.wrap(values)) do
        [] -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  defp map_value_lists(_value), do: nil

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  defp import_readiness_status(row) do
    case normalized_token(Map.get(row, "import_readiness_status")) do
      status when status not in [nil, ""] ->
        status

      _blank ->
        cond do
          review_required?(row) -> "review_required"
          import_ready?(row) -> "import_ready"
          true -> nil
        end
    end
  end

  defp import_classification(row) do
    case normalized_token(Map.get(row, "import_classification")) do
      classification when classification not in [nil, ""] ->
        classification

      _blank ->
        cond do
          review_required?(row) -> "review_only"
          import_ready?(row) -> "ready"
          true -> nil
        end
    end
  end

  defp review_required?(row) do
    normalized_token(Map.get(row, "provider_counteroffer_import_status")) ==
      "review_required_before_import" or
      normalized_token(Map.get(row, "required_operator_action")) in [
        "review_provider_counteroffer",
        "review_required",
        "review_required_before_import"
      ] or Map.get(row, "reviewable") == true
  end

  defp import_ready?(row) do
    normalized_token(Map.get(row, "provider_counteroffer_import_status")) in [
      "import_ready",
      "no_import_required"
    ] or
      normalized_token(Map.get(row, "required_operator_action")) in [
        "none",
        "no_import_required"
      ]
  end
end
