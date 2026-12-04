defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContention.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention.DirectionRouting.{
    Correlation,
    RouteMap
  }

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention.CountFields.InvalidInputs

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention.CountFields.CountMaps.{
    GroundStations,
    RequiredOperatorActions,
    ResourceScopes
  }

  # Correlated count maps, which default to `%{}` in the replay summary.
  @map_fields ~w(
    resource_scope_counts contact_contention_ground_station_counts
    contact_contention_contact_id_counts required_operator_action_counts direction_counts
    contact_ids_by_direction direction_routing
  )

  def summary(contention_summary, summary_source, replay_scope) do
    conflict_group_count = summary_integer(contention_summary, "conflict_group_count")

    invalid_contact_input_count =
      summary_integer(contention_summary, "invalid_contact_input_count")

    correlated = correlate(conflict_group_count, invalid_contact_input_count, contention_summary)
    invalid_contact_input_ids = Map.fetch!(correlated, "invalid_contact_input_ids")
    maps = Map.new(@map_fields, &{&1, Map.fetch!(correlated, &1) || %{}})

    %{
      "model" => "artifact_only_candidate_refresh_contact_contention_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(contention_summary, "contact_contention_report.v1"),
      "source_report_count" => summary_integer(contention_summary, "count"),
      "source_report_row_count" => summary_integer(contention_summary, "row_count"),
      "source_report_paths" => Map.get(contention_summary, "paths", []),
      "conflict_group_count" => conflict_group_count,
      "invalid_contact_input_count" => invalid_contact_input_count,
      "invalid_contact_input_ids" => invalid_contact_input_ids,
      "trust_boundary_status" => Map.get(contention_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(contention_summary, "trust_boundaries", []),
      "branch_local_contact_contention_pressure" =>
        conflict_group_count + invalid_contact_input_count > 0 or
          invalid_contact_input_ids not in [nil, []] or
          Enum.any?(maps, fn {_field, map} -> map_size(map) > 0 end),
      "branch_local_contact_contention_conflict_pressure" => conflict_group_count > 0,
      "branch_local_invalid_contact_input_pressure" =>
        invalid_contact_input_count > 0 or invalid_contact_input_ids not in [nil, []],
      "branch_local_contact_contention_review_pressure" =>
        map_size(maps["required_operator_action_counts"]) > 0,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_contact_contention_replay_summary",
        "contact_allocation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_contact_contention_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(maps)
    |> compact_map()
  end

  @doc """
  Correlates raw contention values (keyed by summary field) against the conflict
  group and invalid input counts. Uncorrelated or empty values are `nil`.
  """
  def correlate(conflict_group_count, invalid_contact_input_count, raw) do
    resource_scope_counts =
      ResourceScopes.correlated_counts(
        conflict_group_count,
        Map.get(raw, "resource_scope_counts")
      )

    direction_counts = Correlation.direction_counts_or_nil(Map.get(raw, "direction_counts"))
    raw_contact_ids_by_direction = Map.get(raw, "contact_ids_by_direction")

    contact_id_counts =
      Correlation.contact_id_counts(
        direction_counts,
        raw_contact_ids_by_direction,
        Map.get(raw, "contact_contention_contact_id_counts")
      )

    contact_ids_by_direction =
      Correlation.contact_ids_by_direction(
        direction_counts,
        raw_contact_ids_by_direction,
        contact_id_counts
      )

    %{
      "invalid_contact_input_ids" =>
        InvalidInputs.correlated_ids(
          invalid_contact_input_count,
          Map.get(raw, "invalid_contact_input_ids")
        ),
      "resource_scope_counts" => resource_scope_counts,
      "contact_contention_ground_station_counts" =>
        GroundStations.correlated_counts(
          resource_scope_counts,
          Map.get(raw, "contact_contention_ground_station_counts")
        ),
      "contact_contention_contact_id_counts" => contact_id_counts,
      "required_operator_action_counts" =>
        RequiredOperatorActions.correlated_counts(
          conflict_group_count,
          invalid_contact_input_count,
          Map.get(raw, "required_operator_action_counts")
        ),
      "direction_counts" => direction_counts,
      "contact_ids_by_direction" => contact_ids_by_direction,
      "direction_routing" =>
        RouteMap.field(Correlation.positive_counts(direction_counts), contact_ids_by_direction)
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

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
