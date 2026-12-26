defmodule Orbital.Activity.Timeline.Normalize.InputPolicy do
  @moduledoc false

  alias Orbital.Activity.Lifecycle
  alias Orbital.Activity.Timeline.Normalize

  def invalid_rows(rows) do
    Enum.filter(rows, &(&1["invalid_activity_input"] == true))
  end

  def issue(activity) do
    activity_id_issue(activity["id"]) ||
      activity_type_issue(activity["type"]) ||
      activity_status_issue(activity) ||
      activity_approval_status_issue(activity) ||
      activity_nested_shape_issue(activity) ||
      activity_unit_interval_issue(activity) ||
      activity_identity_issue(activity)
  end

  defp activity_type_issue(type) do
    if valid_activity_type?(type), do: nil, else: "missing_activity_type"
  end

  defp activity_status_issue(activity) do
    status = Lifecycle.row_status(activity)

    if status in Lifecycle.activity_statuses(:string),
      do: nil,
      else: "unsupported_activity_status"
  end

  defp activity_approval_status_issue(activity) do
    approval_status = Lifecycle.row_approval_status(activity)

    if approval_status in Lifecycle.approval_statuses(:string),
      do: nil,
      else: "unsupported_approval_status"
  end

  defp activity_nested_shape_issue(activity) do
    cond do
      malformed_nested_map?(activity, "metadata") ->
        "invalid_activity_metadata"

      malformed_nested_map?(activity, "source_window") ->
        "invalid_source_window"

      true ->
        nil
    end
  end

  @interval_fields for {field, aliases} <-
                         Normalize.FieldValuePolicy.unit_interval_field_aliases(),
                       key <- aliases,
                       do: {key, "invalid_#{field}"}

  defp activity_unit_interval_issue(activity) do
    interval_issue(@interval_fields, activity, Map.get(activity, "metadata"))
  end

  defp interval_issue([], _, _), do: nil

  defp interval_issue([{key, issue} | rest], activity, metadata) do
    if invalid_interval?(activity, key) or invalid_interval?(metadata, key),
      do: issue,
      else: interval_issue(rest, activity, metadata)
  end

  defp invalid_interval?(map, key) do
    case map do
      %{^key => value} -> invalid_unit_interval_value?(value)
      _ -> false
    end
  end

  defp invalid_unit_interval_value?(nil), do: false

  defp invalid_unit_interval_value?(value) do
    case Orbital.Artifact.Encoding.numeric_value(value) do
      value when is_number(value) -> value < 0.0 or value > 1.0
      _value -> false
    end
  end

  defp malformed_nested_map?(activity, field) do
    case Map.fetch(activity, field) do
      {:ok, nil} -> false
      {:ok, value} -> not is_map(value)
      :error -> false
    end
  end

  defp activity_identity_issue(activity),
    do: identity_issue(Normalize.stable_identity_paths(), activity)

  defp identity_issue([], _), do: nil

  defp identity_issue([{field, path} | rest], activity) do
    value = activity_path_value(activity, path)

    if value in [nil, ""] or (is_binary(value) and Normalize.stable_activity_id?(value)),
      do: identity_issue(rest, activity),
      else: "invalid_#{field}"
  end

  defp activity_path_value(activity, [field | rest]) do
    case activity do
      %{^field => value} when rest == [] -> value
      %{^field => nested} -> activity_path_value(nested, rest)
      _ -> nil
    end
  end

  defp activity_id_issue(id) when id in [nil, ""], do: "missing_activity_id"

  defp activity_id_issue(id) when is_binary(id),
    do: if(Normalize.stable_activity_id?(id), do: nil, else: "invalid_activity_id")

  defp activity_id_issue(_id), do: "invalid_activity_id"

  defp valid_activity_type?(type) when is_binary(type), do: type != ""
  defp valid_activity_type?(_type), do: false
end
