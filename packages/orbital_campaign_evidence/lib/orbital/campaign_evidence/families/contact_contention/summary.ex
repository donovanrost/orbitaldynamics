defmodule Orbital.CampaignEvidence.Families.ContactContention.Summary do
  @moduledoc """
  The summary declaration of the `contact_contention_report.v2` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`). Every count map, id list and direction route is kept only
  when it correlates with the conflict group and invalid input counts the reports declare
  (`__MODULE__.Correlation`, shared with the replay summary and the communication pressure
  contracts). `__MODULE__.Report` reads one report; `view/1` computes what the correlations of
  one report need once (the `prepare` step), and the fields read it.
  """

  alias __MODULE__.Correlation
  alias __MODULE__.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.Direction
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NumericValue
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2, sorted_string_values: 1]

  @doc "The summary declaration."
  def declaration do
    %{
      prepare: &Map.put(&1, "__view", view(&1)),
      header: %{
        contract: {:constant, "contact_contention_report.v2"},
        trust: {:report, [{:fun, &row_trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"direction_counts", :count_maps, &view(&1, :direction_counts)},
           {"contact_ids_by_direction", :string_lists, &view(&1, :contact_ids_by_direction)},
           {"row_count", :sum_count, &(view(&1, :groups) + view(&1, :invalid))},
           {"conflict_group_count", :sum_count, &view(&1, :groups)},
           {"invalid_contact_input_count", :sum_count, &view(&1, :invalid)},
           {"resource_scope_counts", :count_maps, &view(&1, :resource_scope_counts)},
           {"contact_contention_ground_station_counts", :count_maps,
            &view(&1, :ground_station_counts)},
           {"contact_contention_contact_id_counts", :count_maps, &view(&1, :contact_id_counts)},
           {"required_operator_action_counts", :count_maps,
            &view(&1, :required_operator_action_counts)}
         ]},
        {:put, "invalid_contact_input_ids",
         fn reports ->
           case Enum.flat_map(reports, &view(&1, :invalid_input_ids)) do
             [] -> nil
             ids -> ids
           end
         end},
        {:merge,
         fn fields ->
           direction_counts = Correlation.direction_counts_or_nil(fields["direction_counts"])

           %{
             "direction_counts" => direction_counts,
             "direction_routing" =>
               Correlation.route_map(
                 Correlation.positive_counts(direction_counts),
                 fields["contact_ids_by_direction"]
               )
           }
         end}
      ]
    }
  end

  defp view(report, key), do: report |> Map.fetch!("__view") |> Map.fetch!(key)

  # What the correlations of one report need: its directions (see `report_directions/1`), the
  # conflict group and invalid input counts and the counts correlated with them.
  defp view(report) do
    groups = conflict_group_count(report)
    invalid = Report.invalid_input_count(report)
    directions = report_directions(report)

    resource_scope_counts =
      Correlation.resource_scope_counts(
        groups,
        conflict_group_token_counts(report, "resource_scope") || %{}
      )

    action_counts =
      Orbital.Lineage.Aggregate.count_maps([
        conflict_group_token_counts(report, "required_operator_action"),
        Report.invalid_input_operator_action_counts(report)
      ])

    Map.merge(directions, %{
      groups: groups,
      invalid: invalid,
      invalid_input_ids:
        invalid |> Correlation.invalid_input_ids(Report.invalid_input_ids(report)) |> List.wrap(),
      resource_scope_counts: resource_scope_counts,
      ground_station_counts:
        Correlation.ground_station_counts(
          resource_scope_counts,
          conflict_group_stable_id_counts(report, "ground_station_id")
        ),
      contact_id_counts:
        Correlation.contact_id_counts(
          directions.raw_direction_counts,
          directions.raw_contact_ids_by_direction,
          directions.group_contact_id_counts
        ),
      required_operator_action_counts:
        Correlation.required_operator_action_counts(groups, invalid, action_counts || %{})
    })
  end

  # The trust boundaries of the conflict groups and invalid inputs.
  defp row_trust_boundaries(report) do
    for row <-
          Map.get(report, "conflict_groups", []) ++ Map.get(report, "invalid_contact_inputs", []),
        value <-
          [
            Map.get(row, "trust_boundary"),
            get_in(row, ["provenance", "trust_boundary"]),
            get_in(row, ["metadata", "trust_boundary"])
            | List.wrap(Map.get(row, "trust_boundaries"))
          ],
        do: value
  end

  # What one report says about its directions, read once: the raw direction counts and
  # contact ids by direction (from its conflict groups, or else its own maps), the
  # contact id counts of its conflict groups, and those correlated with each other.
  defp report_directions(report) do
    pairs = Report.direction_contact_pairs(report)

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
