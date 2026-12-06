defmodule Orbital.Activity.Timeline.Normalize.InputNormalization do
  @moduledoc false

  alias Orbital.Activity.Timeline.Normalize

  def normalize({activity, sequence}, opts) do
    case to_map(activity, sequence) do
      {:ok, activity} ->
        Normalize.normalize_valid_activity(activity, Keyword.put(opts, :sequence, sequence))

      {:error, row} ->
        Map.drop(row, ["id"])
    end
  end

  def to_map(activity, sequence) do
    case safe_activity_to_map(activity) do
      {:ok, activity} ->
        case Normalize.activity_input_issue(activity) do
          nil -> {:ok, activity}
          reason -> {:error, Normalize.invalid_activity_input_row(activity, sequence, reason)}
        end

      {:error, reason, source_activity} ->
        {:error, Normalize.invalid_activity_input_row(source_activity, sequence, reason)}
    end
  end

  defp safe_activity_to_map(activity) do
    {:ok, Normalize.activity_to_map(activity)}
  rescue
    _error ->
      {:error, "invalid_activity_shape", %{"raw_input" => inspect(activity)}}
  end
end
