defmodule OrbitalDynamics.Activity.Normalize.InputPolicy do
  @moduledoc false

  alias OrbitalDynamics.Activity.Lifecycle
  alias OrbitalDynamics.Activity.Normalize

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

  defp activity_unit_interval_issue(activity) do
    Enum.find_value(Normalize.unit_interval_field_aliases(), fn {field, aliases} ->
      if invalid_unit_interval_declared?(activity, aliases),
        do: "invalid_#{field}"
    end)
  end

  defp invalid_unit_interval_declared?(activity, aliases) do
    Enum.any?(aliases, fn field_alias ->
      activity
      |> unit_interval_candidate_values(field_alias)
      |> Enum.any?(&invalid_unit_interval_value?/1)
    end)
  end

  defp unit_interval_candidate_values(activity, field) do
    [
      Map.get(activity, field),
      get_in(activity, ["metadata", field])
    ]
    |> Enum.reject(&is_nil/1)
  end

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

  defp activity_identity_issue(activity) do
    Enum.find_value(Normalize.stable_identity_paths(), fn {field, path} ->
      case activity_path_value(activity, path) do
        :missing ->
          nil

        value when value in [nil, ""] ->
          nil

        value when is_binary(value) ->
          if Normalize.stable_activity_id?(value), do: nil, else: "invalid_#{field}"

        _value ->
          "invalid_#{field}"
      end
    end)
  end

  defp activity_path_value(%{} = activity, [field]) do
    case Map.fetch(activity, field) do
      {:ok, value} -> value
      :error -> :missing
    end
  end

  defp activity_path_value(%{} = activity, [field | rest]) do
    case Map.fetch(activity, field) do
      {:ok, nil} -> :missing
      {:ok, %{} = nested} -> activity_path_value(nested, rest)
      {:ok, _value} -> :missing
      :error -> :missing
    end
  end

  defp activity_path_value(_activity, _path), do: :missing

  defp activity_id_issue(id) when id in [nil, ""], do: "missing_activity_id"

  defp activity_id_issue(id) when is_binary(id),
    do: if(Normalize.stable_activity_id?(id), do: nil, else: "invalid_activity_id")

  defp activity_id_issue(_id), do: "invalid_activity_id"

  defp valid_activity_type?(type) when is_binary(type), do: type != ""
  defp valid_activity_type?(_type), do: false
end
