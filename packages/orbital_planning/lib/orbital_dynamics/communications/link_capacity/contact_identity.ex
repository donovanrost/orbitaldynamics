defmodule OrbitalDynamics.Communications.LinkCapacity.ContactIdentity do
  @moduledoc false

  alias OrbitalDynamics.Artifact.Encoding

  @stable_fields ~w(scenario_id spacecraft_id satellite_id ground_station_id)

  def stable_fields, do: @stable_fields

  def contact_id!(contact) do
    case contact_id_or_nil(contact) do
      value when is_binary(value) and value != "" -> value
      _value -> raise ArgumentError, "contact id is required"
    end
  end

  def contact_id_or_nil(contact) do
    case Map.get(contact, "id") || Map.get(contact, "contact_id") ||
           Map.get(contact, "activity_id") do
      value when is_binary(value) and value != "" -> Encoding.stable_id_or_nil(value)
      value when is_atom(value) and not is_nil(value) -> Encoding.stable_id_or_nil(value)
      value when is_integer(value) -> Encoding.stable_id_or_nil(value)
      _value -> nil
    end
  end

  def ground_station_id(contact), do: Encoding.stable_id_or_nil(contact["ground_station_id"])

  def contact_id_issue(contact) do
    raw_id =
      Map.get(contact, "id") || Map.get(contact, "contact_id") ||
        Map.get(contact, "activity_id")

    cond do
      raw_id in [nil, ""] -> "missing_contact_id"
      Encoding.stable_id?(raw_id) -> nil
      true -> "invalid_contact_id"
    end
  end

  def contact_identity_issue(contact) do
    Enum.find_value(@stable_fields, fn field ->
      value = Map.get(contact, field)

      cond do
        value in [nil, ""] -> nil
        Encoding.stable_id?(value) -> nil
        true -> "invalid_#{field}"
      end
    end)
  end

  def spacecraft_id(contact) do
    spacecraft_identity_value(contact["spacecraft_id"]) ||
      spacecraft_identity_value(contact["satellite_id"]) ||
      spacecraft_identity_value(contact["spacecraft"]) ||
      spacecraft_identity_value(contact["satellite"])
  end

  defp spacecraft_identity_value(%{} = spacecraft) do
    Enum.find_value(["spacecraft_id", "satellite_id", "id"], fn field ->
      spacecraft_identity_value(Map.get(spacecraft, field))
    end)
  end

  defp spacecraft_identity_value(value), do: Encoding.stable_id_or_nil(value)
end
