defmodule OrbitalDynamics.Activity.Lifecycle.StateSummaryMetricsPolicy do
  @moduledoc false

  def duplicate_match_count(matches) when length(matches) > 1, do: length(matches)
  def duplicate_match_count(_matches), do: 0

  def lifecycle_state_match_activity_ids(matches) do
    matches
    |> Enum.map(&(Map.get(&1, "id") || Map.get(&1, "activity_id")))
    |> OrbitalDynamics.Timeline.Rows.sorted_uniq()
  end

  def lifecycle_state_operator_action_reason_counts(rows) do
    rows
    |> Enum.flat_map(
      &OrbitalDynamics.Timeline.CollectionValuePolicy.list_value(&1, "operator_action_reasons")
    )
    |> Enum.frequencies()
    |> OrbitalDynamics.Timeline.CountSummaryPolicy.sort_count_map()
  end

  def lifecycle_state_timeline_ids(rows, predicate) do
    rows
    |> Enum.filter(predicate)
    |> Enum.map(& &1["timeline_id"])
    |> OrbitalDynamics.Timeline.Rows.sorted_uniq()
  end

  def lifecycle_state_activity_ids(rows) do
    rows
    |> Enum.flat_map(fn row ->
      [
        row["activity_id"],
        row["planned_activity_id"],
        row["realized_activity_id"]
        | OrbitalDynamics.Timeline.CollectionValuePolicy.list_value(row, "planned_activity_ids") ++
            OrbitalDynamics.Timeline.CollectionValuePolicy.list_value(
              row,
              "realized_activity_ids"
            )
      ]
    end)
    |> OrbitalDynamics.Timeline.Rows.sorted_uniq()
  end
end
