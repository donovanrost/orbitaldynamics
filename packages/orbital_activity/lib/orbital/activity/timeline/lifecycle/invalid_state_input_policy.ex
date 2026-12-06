defmodule Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy do
  @moduledoc false

  def optional_input(nil, _sequence), do: nil

  def optional_input(
        %{"invalid_activity_input" => true} = activity,
        _sequence
      ),
      do: Orbital.Activity.Timeline.Normalize.activity_to_map(activity)

  def optional_input(
        %{invalid_activity_input: true} = activity,
        _sequence
      ),
      do: Orbital.Activity.Timeline.Normalize.activity_to_map(activity)

  def optional_input(activity, sequence) do
    case Orbital.Activity.Timeline.Normalize.activity_input_to_map(activity, sequence) do
      {:ok, activity} -> activity
      {:error, row} -> row
    end
  end

  def invalid_row?(%{"invalid_activity_input" => true}), do: true
  def invalid_row?(%{invalid_activity_input: true}), do: true
  def invalid_row?(_activity), do: false

  def invalid?(planned_activity, realized_activity) do
    planned_activity
    |> invalid_rows(realized_activity)
    |> Enum.any?()
  end

  def invalid_count(planned_activity, realized_activity) do
    planned_activity
    |> invalid_rows(realized_activity)
    |> length()
    |> case do
      0 -> nil
      count -> count
    end
  end

  def invalid_reasons(planned_activity, realized_activity) do
    reasons =
      planned_activity
      |> invalid_rows(realized_activity)
      |> Enum.map(& &1["invalid_activity_input_reason"])
      |> Orbital.Activity.Timeline.Rows.sorted_uniq()

    if reasons == [], do: nil, else: reasons
  end

  def state_activity_id(%{"invalid_activity_input" => true, "activity_id" => activity_id}),
    do: activity_id

  def state_activity_id(activity), do: Orbital.Activity.Timeline.Normalize.activity_id(activity)

  def state_timeline_id(%{"invalid_activity_input" => true, "timeline_id" => timeline_id}),
    do: timeline_id

  def state_timeline_id(activity),
    do: Orbital.Activity.Timeline.Normalize.activity_timeline_id(activity)

  def status_state_activity_id(planned_activity, realized_activity) do
    (planned_activity && state_activity_id(planned_activity)) ||
      (realized_activity && state_activity_id(realized_activity))
  end

  def status_state_timeline_id(planned_activity, realized_activity) do
    (planned_activity && state_timeline_id(planned_activity)) ||
      (realized_activity && state_timeline_id(realized_activity))
  end

  defp invalid_rows(planned_activity, realized_activity) do
    [planned_activity, realized_activity]
    |> Enum.filter(fn
      %{"invalid_activity_input" => true} -> true
      _activity -> false
    end)
  end
end
