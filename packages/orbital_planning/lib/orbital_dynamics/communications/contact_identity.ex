defmodule OrbitalDynamics.Communications.ContactIdentity do
  @moduledoc """
  Identity of a contact row: its id, spacecraft and station ids, the stable-id
  validation issues, grouping helpers and the station-calendar id/number lists
  carried on a row. Shared by the filter, allocation, contention and link-capacity
  pipelines; the stable identity fields each pipeline validates are declared here
  as data.
  """

  alias Orbital.Artifact.Encoding

  @identity_fields %{
    allocation: ~w(
      scenario_id
      spacecraft_id
      satellite_id
      ground_station_id
      source_window_id
      station_calendar_entry_id
      station_reservation_id
    ),
    contention: ~w(
      scenario_id
      spacecraft_id
      satellite_id
      ground_station_id
      source_window_id
    ),
    filter: ~w(
      scenario_id
      spacecraft_id
      ground_station_id
      source_window_id
      station_calendar_entry_id
      station_reservation_id
    ),
    link_capacity: ~w(scenario_id spacecraft_id satellite_id ground_station_id)
  }

  @doc "The identity fields a pipeline (`:allocation`, `:contention`, `:filter`, `:link_capacity`) requires to be stable ids."
  def stable_identity_fields(pipeline), do: Map.fetch!(@identity_fields, pipeline)

  @doc "The contact's stable id; raises when it has none. `nil` stays `nil`."
  def contact_id(nil), do: nil

  def contact_id(contact) do
    case contact_id_or_nil(contact) do
      value when is_binary(value) and value != "" -> value
      _value -> raise ArgumentError, "contact id is required"
    end
  end

  def contact_id_or_nil(nil), do: nil

  def contact_id_or_nil(contact) do
    case Map.get(contact, "id") || Map.get(contact, "contact_id") ||
           Map.get(contact, "activity_id") do
      value when is_binary(value) and value != "" -> Encoding.stable_id_or_nil(value)
      value when is_atom(value) and not is_nil(value) -> Encoding.stable_id_or_nil(value)
      value when is_integer(value) -> Encoding.stable_id_or_nil(value)
      _value -> nil
    end
  end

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

  @doc "The first `invalid_<field>` issue among `fields` that hold a value which is not a stable id."
  def contact_identity_issue(contact, fields) do
    Enum.find_value(fields, fn field ->
      value = Map.get(contact, field)

      cond do
        value in [nil, ""] -> nil
        Encoding.stable_id?(value) -> nil
        true -> "invalid_#{field}"
      end
    end)
  end

  @doc """
  The contact's spacecraft id. With `scenario_fallback` (the default) a contact without
  a spacecraft falls back to its scenario id.
  """
  def spacecraft_id(contact, scenario_fallback \\ true) do
    spacecraft_identity_value(contact["spacecraft_id"]) ||
      spacecraft_identity_value(contact["satellite_id"]) ||
      spacecraft_identity_value(contact["spacecraft"]) ||
      spacecraft_identity_value(contact["satellite"]) ||
      if(scenario_fallback, do: Encoding.stable_id_or_nil(contact["scenario_id"]))
  end

  def ground_station_id(contact), do: Encoding.stable_id_or_nil(contact["ground_station_id"])

  def group_ground_station_ids(contacts) do
    contacts
    |> Enum.map(&Encoding.stable_id_or_nil(&1["ground_station_id"]))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def group_spacecraft_ids(contacts) do
    contacts
    |> Enum.map(&spacecraft_id/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def group_stable_ids(contacts, field) do
    contacts
    |> Enum.map(&Encoding.stable_id_or_nil(&1[field]))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def group_ground_station_id([ground_station_id]), do: ground_station_id
  def group_ground_station_id(_ground_station_ids), do: "multi_station"

  def group_direction(contacts) do
    case group_directions(contacts) do
      [direction] -> direction
      [] -> "downlink"
      _directions -> "mixed"
    end
  end

  def group_directions(contacts) do
    contacts
    |> Enum.map(&direction/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def direction(%{"direction" => direction}) when is_binary(direction) and direction != "",
    do: direction

  def direction(%{"type" => "command"}), do: "command"
  def direction(%{"type" => "tracking"}), do: "tracking"
  def direction(%{"type" => "health_check"}), do: "health_check"
  def direction(_contact), do: "downlink"

  def sort_key(contact) do
    {
      numeric_or_zero(contact["starts_at_s"]),
      numeric_or_zero(contact["ends_at_s"]),
      contact_id_or_nil(contact) || "",
      Encoding.stable_id_or_nil(contact["scenario_id"]) || "",
      spacecraft_id(contact) || "",
      Encoding.stable_id_or_nil(contact["ground_station_id"]) || "",
      Encoding.stable_id_or_nil(contact["source_window_id"]) || "",
      Encoding.stable_id_or_nil(contact["station_calendar_provider_id"]) || "",
      Encoding.stable_id_or_nil(contact["station_calendar_provider_entry_id"]) || "",
      direction(contact)
    }
  end

  def normalize_station_calendar_id_lists(context) do
    Enum.reduce(
      [
        "station_calendar_overlap_entry_ids",
        "station_calendar_ambiguous_entry_ids",
        "station_calendar_reservation_ids"
      ],
      context,
      fn field, acc ->
        case normalize_id_list(Map.get(acc, field)) do
          nil -> Map.delete(acc, field)
          ids -> Map.put(acc, field, ids)
        end
      end
    )
  end

  def normalize_station_calendar_number_lists(context, numeric) do
    Enum.reduce(
      ["station_calendar_reservation_expires_at_s"],
      context,
      fn field, acc ->
        case normalize_number_list(Map.get(acc, field), numeric) do
          nil -> Map.delete(acc, field)
          values -> Map.put(acc, field, values)
        end
      end
    )
  end

  def contact_station_calendar_entry_id(contact) do
    Encoding.stable_id_or_nil(contact["station_calendar_entry_id"]) ||
      Encoding.stable_id_or_nil(
        get_in(contact, ["source_station_calendar_entry", "station_calendar_entry_id"])
      ) ||
      Encoding.stable_id_or_nil(get_in(contact, ["source_station_calendar_entry", "id"]))
  end

  def contact_station_calendar_provider_id(contact) do
    Encoding.stable_id_or_nil(contact["station_calendar_provider_id"]) ||
      Encoding.stable_id_or_nil(
        get_in(contact, ["source_station_calendar_entry", "station_calendar_provider_id"])
      ) ||
      Encoding.stable_id_or_nil(get_in(contact, ["source_station_calendar_entry", "provider_id"])) ||
      Encoding.stable_id_or_nil(get_in(contact, ["provenance", "provider_id"]))
  end

  def contact_station_calendar_provider_entry_id(contact) do
    Encoding.stable_id_or_nil(contact["station_calendar_provider_entry_id"]) ||
      Encoding.stable_id_or_nil(
        get_in(contact, ["source_station_calendar_entry", "station_calendar_provider_entry_id"])
      ) ||
      Encoding.stable_id_or_nil(
        get_in(contact, ["source_station_calendar_entry", "provider_entry_id"])
      ) ||
      Encoding.stable_id_or_nil(get_in(contact, ["source_station_calendar_entry", "id"]))
  end

  def reservation_expires_at_s(contact, numeric) do
    [
      contact["station_reservation_expires_at_s"],
      contact["reservation_expires_at_s"],
      contact["reservation_hold_expires_at_s"],
      contact["hold_expires_at_s"],
      contact["expires_at_s"],
      contact["expires_at"],
      get_in(contact, ["source_station_calendar_entry", "station_reservation_expires_at_s"]),
      get_in(contact, ["source_station_calendar_entry", "reservation_expires_at_s"]),
      get_in(contact, ["source_station_calendar_entry", "reservation_hold_expires_at_s"]),
      get_in(contact, ["source_station_calendar_entry", "hold_expires_at_s"]),
      get_in(contact, ["source_station_calendar_entry", "expires_at_s"])
    ]
    |> Enum.find_value(numeric)
  end

  def derive_station_calendar_counts(context) do
    context
    |> derive_station_calendar_count(
      "station_calendar_overlap_count",
      "station_calendar_overlap_entry_ids"
    )
    |> derive_station_calendar_count(
      "station_calendar_ambiguous_entry_count",
      "station_calendar_ambiguous_entry_ids"
    )
    |> derive_station_calendar_count(
      "station_calendar_reservation_overlap_count",
      "station_calendar_reservation_ids"
    )
  end

  defp normalize_id_list(nil), do: nil

  defp normalize_id_list(values) when is_list(values) do
    values
    |> Enum.flat_map(&id_values/1)
    |> Enum.flat_map(&stable_id_value/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp normalize_id_list(value), do: normalize_id_list([value])

  defp normalize_number_list(nil, _numeric), do: nil

  defp normalize_number_list(values, numeric) when is_list(values) do
    values
    |> List.flatten()
    |> Enum.map(numeric)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      numbers -> numbers
    end
  end

  defp normalize_number_list(value, numeric), do: normalize_number_list([value], numeric)

  defp derive_station_calendar_count(context, count_field, id_field) do
    case Map.get(context, id_field) do
      ids when is_list(ids) -> Map.put(context, count_field, length(ids))
      _ids -> context
    end
  end

  defp id_values(%{} = value) do
    ["id", "station_calendar_entry_id", "station_reservation_id", "reservation_id"]
    |> Enum.flat_map(fn key ->
      case Map.get(value, key) do
        nil -> []
        nested when is_list(nested) -> nested
        nested -> [nested]
      end
    end)
  end

  defp id_values(value), do: [value]

  defp stable_id_value(nil), do: []
  defp stable_id_value(value) when is_boolean(value), do: []

  defp stable_id_value(value) when is_atom(value),
    do: value |> Atom.to_string() |> stable_id_value()

  defp stable_id_value("nil"), do: []

  defp stable_id_value(value) when is_binary(value),
    do: if(Encoding.stable_id?(value), do: [value], else: [])

  defp stable_id_value(value) when is_integer(value),
    do: value |> Integer.to_string() |> stable_id_value()

  defp stable_id_value(_value), do: []

  defp spacecraft_identity_value(%{} = spacecraft) do
    Enum.find_value(["spacecraft_id", "satellite_id", "id"], fn field ->
      spacecraft_identity_value(Map.get(spacecraft, field))
    end)
  end

  defp spacecraft_identity_value(value), do: Encoding.stable_id_or_nil(value)

  defp numeric_or_zero(value), do: Encoding.numeric_or_nil(value) || 0.0
end
