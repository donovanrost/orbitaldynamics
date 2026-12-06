defmodule OrbitalDynamics.Communications.LinkCapacity.ContactFeedback do
  @moduledoc false

  alias OrbitalDynamics.Communications.ProviderResult
  alias Orbital.Artifact.Encoding

  def context(contacts) do
    %{
      "contact_success" => aggregate_boolean(contacts, "contact_success"),
      "contact_result" => aggregate_string(contacts, "contact_result"),
      "contact_success_factor" => aggregate_factor(contacts, "contact_success_factor"),
      "contact_success_factor_source" =>
        aggregate_factor_source(
          contacts,
          "contact_success_factor",
          "contact_success_factor_source"
        ),
      "command_success" => aggregate_boolean(contacts, "command_success"),
      "command_result" => aggregate_string(contacts, "command_result"),
      "command_success_factor" => aggregate_factor(contacts, "command_success_factor"),
      "command_success_factor_source" =>
        aggregate_factor_source(
          contacts,
          "command_success_factor",
          "command_success_factor_source"
        )
    }
    |> Encoding.compact_map()
  end

  def value(contact, key) do
    case Map.fetch(contact, key) do
      {:ok, nil} -> get_in(contact, ["metadata", key])
      {:ok, value} -> value
      :error -> get_in(contact, ["metadata", key])
    end
  end

  defp aggregate_boolean(contacts, key) do
    values =
      contacts
      |> Enum.map(&boolean_feedback_value(&1, key))
      |> Enum.reject(&is_nil/1)

    cond do
      Enum.any?(values, &(&1 == false)) -> false
      Enum.any?(values, &(&1 == true)) -> true
      true -> nil
    end
  end

  defp aggregate_factor(contacts, key) do
    contacts
    |> Enum.map(&Encoding.numeric_or_nil(value(&1, key)))
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  defp aggregate_factor_source(contacts, factor_key, source_key) do
    contacts
    |> Enum.filter(&is_number(Encoding.numeric_or_nil(value(&1, factor_key))))
    |> Enum.map(&value(&1, source_key))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> case do
      [source] -> source
      [_source | _rest] -> "mixed_feedback_sources"
      [] -> nil
    end
  end

  defp aggregate_string(contacts, key) do
    contacts
    |> Enum.map(&ProviderResult.artifact_value(value(&1, key)))
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [value] -> value
      [_value | _rest] -> "mixed"
      [] -> nil
    end
  end

  defp boolean_feedback_value(contact, key) do
    contact
    |> value(key)
    |> boolean_value()
  end

  defp boolean_value(value) when is_boolean(value), do: value

  defp boolean_value(value) when is_number(value) do
    cond do
      value == 1 -> true
      value == 0 -> false
      true -> nil
    end
  end

  defp boolean_value(value) when is_binary(value) do
    case String.downcase(String.trim(value)) do
      "true" -> true
      "1" -> true
      "false" -> false
      "0" -> false
      _value -> nil
    end
  end

  defp boolean_value(_value), do: nil
end
