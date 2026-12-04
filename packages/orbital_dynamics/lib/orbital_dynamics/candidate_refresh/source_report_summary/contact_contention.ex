defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.Direction
  # Summarizes the `contact_contention_report.v1` inputs of a candidate refresh. Every
  # count map, id list and direction route is kept only when it correlates with the
  # conflict group and invalid input counts the reports declare.

  alias __MODULE__.CountFields.CountMaps.GroundStations
  alias __MODULE__.CountFields.CountMaps.RequiredOperatorActions
  alias __MODULE__.CountFields.CountMaps.ResourceScopes
  alias __MODULE__.CountFields.InvalidInputs
  alias __MODULE__.DirectionRouting.ConflictGroupDirections.ContactPairs
  alias __MODULE__.DirectionRouting.Correlation
  alias __MODULE__.DirectionRouting.RouteMap
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NumericValue
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      numeric_report_count: 2,
      report_count: 1,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1
    ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed input
  # raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)
    trust_boundaries = trust_boundaries(reports)

    source_fields = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "contact_contention_report.v1",
      "count" => length(sources),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }

    directions = Enum.map(reports, &report_directions/1)

    source_fields
    |> Map.merge(direction_fields(directions))
    |> Map.merge(count_fields(reports, directions))
    |> compact_map()
  end

  defp trust_boundaries(reports) do
    reports
    |> source_report_trust_boundaries()
    |> Kernel.++(
      Enum.flat_map(reports, fn report ->
        source_report_trust_boundaries(
          Map.get(report, "conflict_groups", []) ++ Map.get(report, "invalid_contact_inputs", [])
        )
      end)
    )
    |> Enum.uniq()
    |> Enum.sort()
  end

  ## Direction routing

  # What one report says about its directions, read once: the raw direction counts and
  # contact ids by direction (from its conflict groups, or else its own maps), the
  # contact id counts of its conflict groups, and those correlated with each other.
  defp report_directions(report) do
    pairs = ContactPairs.direction_contact_pairs(report)

    raw_direction_counts =
      case pairs do
        [] -> declared_direction_counts(Map.get(report, "direction_counts"))
        pairs -> pairs |> ids_by_direction() |> id_counts()
      end

    direction_counts = Correlation.direction_counts_or_nil(raw_direction_counts)
    group_contact_id_counts = conflict_group_contact_id_counts(report)

    raw_contact_ids_by_direction =
      case pairs do
        [] -> declared_contact_ids_by_direction(Map.get(report, "contact_ids_by_direction"))
        pairs -> ids_by_direction(pairs)
      end

    contact_id_counts =
      Correlation.contact_id_counts(
        direction_counts,
        raw_contact_ids_by_direction,
        group_contact_id_counts || Map.get(report, "contact_contention_contact_id_counts")
      )

    %{
      raw_direction_counts: raw_direction_counts,
      raw_contact_ids_by_direction: raw_contact_ids_by_direction,
      group_contact_id_counts: group_contact_id_counts,
      direction_counts: direction_counts,
      contact_ids_by_direction:
        Correlation.contact_ids_by_direction(
          direction_counts,
          raw_contact_ids_by_direction,
          contact_id_counts
        )
    }
  end

  defp direction_fields(directions) do
    direction_counts =
      directions
      |> Enum.map(& &1.direction_counts)
      |> merge_count_maps()
      |> Correlation.direction_counts_or_nil()

    contact_ids_by_direction =
      directions |> Enum.map(& &1.contact_ids_by_direction) |> merge_string_list_maps()

    %{
      "direction_counts" => direction_counts,
      "contact_ids_by_direction" => contact_ids_by_direction,
      "direction_routing" =>
        RouteMap.field(Correlation.positive_counts(direction_counts), contact_ids_by_direction)
    }
  end

  defp ids_by_direction(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_ids(values)} end)
    |> non_empty_map()
  end

  defp id_counts(nil), do: nil
  defp id_counts(ids_by_key), do: Map.new(ids_by_key, fn {key, ids} -> {key, length(ids)} end)

  defp sorted_ids(values) do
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

  defp declared_direction_counts(%{} = counts) do
    counts
    |> Enum.reduce(%{}, fn {direction, count}, acc ->
      case {Direction.normalize(direction), NumericValue.value(count)} do
        {nil, _count} ->
          acc

        {_direction, nil} ->
          acc

        {direction, count} when direction not in ["mixed", "contact"] ->
          direction = ValueEncoding.stable_id_or_nil(direction)
          count = trunc(count)

          if direction && count > 0,
            do: Map.update(acc, direction, count, &(&1 + count)),
            else: acc

        {_direction, _count} ->
          acc
      end
    end)
    |> non_empty_map()
  end

  defp declared_direction_counts(_counts), do: nil

  defp declared_contact_ids_by_direction(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_string_values(List.wrap(values)) do
        [] -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  defp declared_contact_ids_by_direction(_value_map), do: nil

  ## Counts

  defp count_fields(reports, directions) do
    # {conflict group count, invalid contact input count} per report.
    counts = Enum.map(reports, &{conflict_group_count(&1), InvalidInputs.count(&1)})

    count_sums = %{
      "row_count" => counts |> Enum.map(fn {groups, invalid} -> groups + invalid end) |> sum(),
      "conflict_group_count" => counts |> Enum.map(&elem(&1, 0)) |> sum(),
      "invalid_contact_input_count" => counts |> Enum.map(&elem(&1, 1)) |> sum(),
      "invalid_contact_input_ids" =>
        reports
        |> Enum.zip(counts)
        |> Enum.flat_map(fn {report, {_groups, invalid}} ->
          invalid |> InvalidInputs.correlated_ids(InvalidInputs.ids(report)) |> List.wrap()
        end)
        |> case do
          [] -> nil
          ids -> ids
        end
    }

    resource_scope_counts =
      reports
      |> Enum.zip(counts)
      |> Enum.map(fn {report, {groups, _invalid}} ->
        ResourceScopes.correlated_counts(
          groups,
          conflict_group_token_counts(report, "resource_scope") || %{}
        )
      end)

    ground_station_counts =
      reports
      |> Enum.zip(resource_scope_counts)
      |> Enum.map(fn {report, resource_scope_counts} ->
        GroundStations.correlated_counts(
          resource_scope_counts,
          conflict_group_stable_id_counts(report, "ground_station_id")
        )
      end)

    contact_id_counts =
      Enum.map(directions, fn direction ->
        Correlation.contact_id_counts(
          direction.raw_direction_counts,
          direction.raw_contact_ids_by_direction,
          direction.group_contact_id_counts
        )
      end)

    required_operator_action_counts =
      reports
      |> Enum.zip(counts)
      |> Enum.map(fn {report, {groups, invalid}} ->
        action_counts =
          [
            conflict_group_token_counts(report, "required_operator_action"),
            InvalidInputs.required_operator_action_counts(report)
          ]
          |> merge_count_maps()

        RequiredOperatorActions.correlated_counts(groups, invalid, action_counts || %{})
      end)

    Map.merge(count_sums, %{
      "resource_scope_counts" => merge_count_maps(resource_scope_counts),
      "contact_contention_ground_station_counts" => merge_count_maps(ground_station_counts),
      "contact_contention_contact_id_counts" => merge_count_maps(contact_id_counts),
      "required_operator_action_counts" => merge_count_maps(required_operator_action_counts)
    })
  end

  defp sum(counts), do: counts |> Enum.map(&report_count/1) |> Enum.sum()

  ## Conflict groups

  defp conflict_groups(report), do: Map.get(report, "conflict_groups", [])

  defp conflict_group_count(report) do
    case numeric_report_count(report, "conflict_group_count") do
      0 -> report |> conflict_groups() |> length()
      count -> count
    end
  end

  defp conflict_group_token_counts(report, field) do
    report
    |> conflict_groups()
    |> Enum.map(&NormalizedToken.value(Map.get(&1, field)))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> frequencies()
  end

  defp conflict_group_stable_id_counts(report, field) do
    report
    |> conflict_groups()
    |> Enum.map(&ValueEncoding.stable_id_or_nil(Map.get(&1, field)))
    |> Enum.reject(&is_nil/1)
    |> frequencies()
  end

  defp conflict_group_contact_id_counts(report) do
    report
    |> conflict_groups()
    |> Enum.flat_map(&(&1 |> Map.get("contact_ids", []) |> List.wrap()))
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> frequencies()
  end

  defp frequencies(values), do: values |> Enum.frequencies() |> non_empty_map()

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
