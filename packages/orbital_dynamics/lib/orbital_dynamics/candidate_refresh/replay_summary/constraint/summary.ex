defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Constraint.Summary do
  @moduledoc false

  @count_fields ~w(downlink_gap_row_count resource_margin_row_count)

  @resource_map_fields ~w(constraint_resource_counts constraint_spacecraft_counts)

  @routing_map_fields ~w(
    ground_station_counts constraint_metric_counts constraint_id_counts
    source_activity_id_counts
  ) ++ @resource_map_fields

  @map_fields ["status_counts" | @routing_map_fields]

  def summary(constraint_summary, summary_source, replay_scope) do
    fields = fields(constraint_summary)

    %{
      "model" => "artifact_only_candidate_refresh_constraint_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(constraint_summary, "constraint_report.v1"),
      "source_report_count" => summary_integer(constraint_summary, "count"),
      "source_report_row_count" => summary_integer(constraint_summary, "row_count"),
      "source_report_paths" => Map.get(constraint_summary, "paths", []),
      "trust_boundary_status" => Map.get(constraint_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(constraint_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_constraint_replay_summary",
        "objective_generation" => "not_performed_by_summary",
        "resource_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_constraint_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> compact_map()
  end

  def pressure_fields(constraint_summary), do: constraint_summary |> fields() |> pressure()

  defp fields(constraint_summary) do
    Map.new(@count_fields, &{&1, summary_integer(constraint_summary, &1)})
    |> Map.merge(Map.new(@map_fields, &{&1, Map.get(constraint_summary, &1, %{})}))
  end

  defp pressure(fields) do
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)
    downlink_gap = Map.fetch!(fields, "downlink_gap_row_count") > 0

    resource_margin =
      Map.fetch!(fields, "resource_margin_row_count") > 0 or
        Enum.any?(@resource_map_fields, present?)

    routing = Enum.any?(@routing_map_fields, present?)

    %{
      "branch_local_constraint_pressure" =>
        downlink_gap or present?.("status_counts") or resource_margin or routing,
      "branch_local_downlink_gap_pressure" => downlink_gap,
      "branch_local_resource_margin_pressure" => resource_margin,
      "branch_local_constraint_routing_pressure" => routing
    }
  end

  # Unlike the other replay families, any non-nil contract is kept as-is.
  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract") do
      nil -> default_contract
      contract -> contract
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

  # Unlike most replay families, strings are parsed without trimming.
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

  defp summary_integer(_summary, _field), do: 0

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
