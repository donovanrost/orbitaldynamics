defmodule Orbital.Activity.Timeline.Lifecycle.StateInputPolicy do
  @moduledoc false

  alias Orbital.Activity.Timeline.Normalize

  def groups(activities) do
    rows =
      activities
      |> Enum.with_index(1)
      |> Enum.map(&lifecycle_state_input_row/1)

    {rows, Enum.group_by(rows, &lifecycle_state_row_timeline_id/1)}
  end

  def lifecycle_state_input_row({activity, sequence}) do
    case Normalize.activity_input_to_map(activity, sequence) do
      {:ok, activity} -> Normalize.activity_to_map(activity)
      {:error, row} -> row
    end
  end

  def lifecycle_state_row_timeline_id(row) do
    row["timeline_id"] || get_in(row, ["timeline_identity", "timeline_id"]) ||
      Normalize.activity_timeline_id(row)
  end
end
