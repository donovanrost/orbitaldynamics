defmodule Orbital.Timeline.Feedback.RealizedIdentity do
  @moduledoc false

  @identity_keys ~w(id realized_activity_id planned_activity_id activity_id timeline_id)

  def identifier(map, key, stable_id_validation) do
    case Map.get(map, key) do
      nil ->
        nil

      value when is_binary(value) and value != "" ->
        if(stable?(value, stable_id_validation), do: value)

      value when is_atom(value) ->
        value |> Atom.to_string() |> stable_value(stable_id_validation)

      _value ->
        nil
    end
  end

  def input_identity(activity, stable_id_validation) do
    Enum.find_value(@identity_keys, &identifier(activity, &1, stable_id_validation))
  end

  @checked_keys @identity_keys ++
                  ~w(ground_station_id target_id spacecraft_id resource_id source_window_id scenario_id)

  def input_issue(activity, stable_id_validation) do
    check_identifiers(@checked_keys, activity, stable_id_validation, false)
  end

  defp check_identifiers([], _, _, true), do: nil
  defp check_identifiers([], _, _, false), do: "missing_realized_feedback_id"

  defp check_identifiers([key | rest], activity, validation, found?) do
    case raw_identifier(activity, key) do
      nil ->
        check_identifiers(rest, activity, validation, found?)

      value ->
        if stable?(value, validation),
          do: check_identifiers(rest, activity, validation, found? or key in @identity_keys),
          else: "invalid_realized_feedback_id"
    end
  end

  def source_id(source_activity, stable_id_validation) do
    identifier(source_activity, "id", stable_id_validation) ||
      identifier(source_activity, "realized_activity_id", stable_id_validation)
  end

  def invalid_planned_id(source_activity, stable_id_validation) do
    identifier(source_activity, "planned_activity_id", stable_id_validation) ||
      identifier(source_activity, "activity_id", stable_id_validation) ||
      source_id(source_activity, stable_id_validation)
  end

  def invalid_timeline_id(source_activity, stable_id_validation) do
    identifier(source_activity, "timeline_id", stable_id_validation)
  end

  def id!(activity, stable_id_validation) do
    input_identity(activity, stable_id_validation) || raise(ArgumentError, "id is required")
  end

  def stable_value(value, stable_id_validation) when is_binary(value) do
    if stable?(value, stable_id_validation), do: value
  end

  def stable_value(_value, _stable_id_validation), do: nil

  def stable?(value, stable_id_validation) when is_binary(value),
    do: stable_id_validation.valid?(value)

  def stable?(_value, _stable_id_validation), do: false

  def first_identifier(map, keys, stable_id_validation) do
    Enum.find_value(keys, fn key ->
      value = first_value(map, [key])

      case value do
        nil ->
          nil

        value when is_binary(value) and value != "" ->
          stable_value(value, stable_id_validation)

        value when is_atom(value) ->
          value |> Atom.to_string() |> stable_value(stable_id_validation)

        %{} = nested ->
          identifier(nested, "id", stable_id_validation)

        _value ->
          nil
      end
    end)
  end

  def first_value(map, [key | keys]) do
    case map do
      %{^key => value} when not is_nil(value) -> value
      %{"metadata" => %{^key => value}} when not is_nil(value) -> value
      _ -> first_value(map, keys)
    end
  end

  def first_value(_, []), do: nil

  def normalize_list(nil, _map_keys, _stable_id_validation), do: nil

  def normalize_list(values, map_keys, stable_id_validation) when is_list(values) do
    values
    |> Enum.flat_map(&id_values(&1, map_keys))
    |> normalize_scalar_ids(stable_id_validation)
  end

  def normalize_list(value, map_keys, stable_id_validation) do
    value
    |> id_values(map_keys)
    |> normalize_scalar_ids(stable_id_validation)
  end

  def required_id!(map, key) do
    case Map.get(map, key) do
      value when is_binary(value) and value != "" -> value
      value when is_atom(value) and not is_nil(value) -> Atom.to_string(value)
      _value -> raise ArgumentError, "#{key} is required"
    end
  end

  defp raw_identifier(activity, key) do
    case Map.get(activity, key) do
      nil -> nil
      value when is_binary(value) and value != "" -> value
      value when is_atom(value) -> Atom.to_string(value)
      _value -> nil
    end
  end

  defp id_values(%{} = value, map_keys) do
    Enum.flat_map(map_keys, fn key ->
      case Map.get(value, key) do
        nil -> []
        nested when is_list(nested) -> nested
        nested -> [nested]
      end
    end)
  end

  defp id_values(value, _map_keys), do: [value]

  defp normalize_scalar_ids(values, stable_id_validation) do
    values
    |> Enum.flat_map(&stable_id_values(&1, stable_id_validation))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp stable_id_values(nil, _stable_id_validation), do: []
  defp stable_id_values(value, _stable_id_validation) when is_boolean(value), do: []

  defp stable_id_values(value, stable_id_validation) when is_atom(value) do
    value
    |> Atom.to_string()
    |> stable_id_values(stable_id_validation)
  end

  defp stable_id_values("nil", _stable_id_validation), do: []

  defp stable_id_values(value, stable_id_validation) when is_binary(value) and value != "" do
    if stable?(value, stable_id_validation), do: [value], else: []
  end

  defp stable_id_values(value, stable_id_validation) when is_integer(value) do
    value
    |> Integer.to_string()
    |> stable_id_values(stable_id_validation)
  end

  defp stable_id_values(_value, _stable_id_validation), do: []
end
