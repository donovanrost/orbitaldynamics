defmodule OrbitalDynamics.Communications.ContactNormalization do
  @moduledoc """
  Normalizes a contact row before it is filtered, allocated, contended or checked
  against link capacity: station id aliases, start/end times, station-calendar status
  tokens, the activity type alias and the contact direction.

  The four pipelines (`:allocation`, `:contention`, `:filter`, `:link_capacity`) share
  one engine; what differs between them is declared in `@pipelines`.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.ContactDirection

  @provider_direction_aliases ContactDirection.aliases()

  @contact_type_directions ~w(downlink tracking command health_check)

  @status_fields ~w(
    availability
    status
    station_availability
    station_calendar_status
    station_calendar_precedence_availability
    station_contention_status
    reservation_status
    station_reservation_status
    reservation_match_status
    station_reservation_match_status
  )
  @status_list_fields ~w(station_calendar_overlap_availabilities station_calendar_reservation_statuses)
  @direction_list_fields ~w(directions station_calendar_directions)
  @source_station_calendar_fields ~w(source_station_calendar_entry source_station_calendar_overlaps)

  # Per-pipeline variation, as data.
  #   :type_directions   a `type` equal to one of these also sets `direction`
  #   :source_windows    lift `source_window` details to the row
  #   :direction_lists   normalize the plural direction fields and `throughput_model`
  #   :numeric_fields    fields coerced to numbers when numeric (extendable by the caller)
  @pipelines %{
    allocation: %{
      type_directions: @contact_type_directions,
      source_windows: true,
      direction_lists: false,
      numeric_fields: []
    },
    contention: %{
      type_directions: @contact_type_directions,
      source_windows: false,
      direction_lists: false,
      numeric_fields: ["score"]
    },
    filter: %{
      type_directions: ~w(downlink tracking health_check),
      source_windows: false,
      direction_lists: false,
      numeric_fields: []
    },
    link_capacity: %{
      type_directions: [],
      source_windows: false,
      direction_lists: true,
      numeric_fields: []
    }
  }

  def provider_direction_aliases, do: @provider_direction_aliases

  @doc """
  Normalizes one contact row for `pipeline`.

  Options: `:unavailable_aliases` (required), `:direction_aliases` (default: the
  provider direction aliases), `:type_directions` and `:numeric_fields` (default:
  the pipeline's own; `:numeric_fields` are added to it).
  """
  def normalize(%{} = contact, pipeline, opts) do
    settings = Map.fetch!(@pipelines, pipeline)
    unavailable_aliases = Keyword.fetch!(opts, :unavailable_aliases)
    direction_aliases = Keyword.get(opts, :direction_aliases, @provider_direction_aliases)
    type_directions = Keyword.get(opts, :type_directions, settings.type_directions)
    numeric_fields = Enum.uniq(settings.numeric_fields ++ Keyword.get(opts, :numeric_fields, []))

    contact
    |> Encoding.stringify_keys()
    |> normalize_station_id()
    |> normalize_contact_time("starts_at_s", "start_s")
    |> normalize_contact_time("ends_at_s", "end_s")
    |> normalize_source_window(settings.source_windows)
    |> normalize_numeric_fields(numeric_fields)
    |> normalize_station_calendar_status_fields(
      unavailable_aliases,
      if(settings.direction_lists, do: direction_aliases)
    )
    |> normalize_activity_type_alias()
    |> normalize_contact_direction(direction_aliases, type_directions)
    |> normalize_throughput_model(settings.direction_lists)
  end

  def normalize(contact, _pipeline, _opts) do
    %{
      "invalid_contact_shape" => true,
      "raw_input" => inspect(contact)
    }
  end

  @doc "`ground_station_id` from `station_id` or a nested `ground_station` / `station` map."
  def normalize_station_id(%{"ground_station_id" => station_id} = contact)
      when not is_nil(station_id),
      do: contact

  def normalize_station_id(%{"station_id" => station_id} = contact) when not is_nil(station_id),
    do: Map.put(contact, "ground_station_id", station_id)

  def normalize_station_id(%{} = contact) do
    case nested_station_id(contact) do
      nil -> contact
      station_id -> Map.put(contact, "ground_station_id", station_id)
    end
  end

  def normalize_station_id(contact), do: contact

  @doc "`type` from `activity_type` when the row has no type."
  def normalize_activity_type_alias(%{"type" => type} = contact) when not is_nil(type),
    do: contact

  def normalize_activity_type_alias(%{"activity_type" => type} = contact)
      when is_binary(type) and type != "",
      do: Map.put(contact, "type", type)

  def normalize_activity_type_alias(contact), do: contact

  @doc """
  Normalizes the station-calendar status tokens of a row (and of the source calendar
  entries it carries). With `direction_aliases` the plural direction fields are
  normalized as well.
  """
  def normalize_station_calendar_status_fields(
        row,
        unavailable_aliases,
        direction_aliases \\ nil
      ) do
    row =
      Enum.reduce(@status_fields, row, &normalize_status_field(&2, &1, unavailable_aliases))

    row =
      Enum.reduce(
        @status_list_fields,
        row,
        &normalize_status_list_field(&2, &1, unavailable_aliases)
      )

    row =
      if direction_aliases do
        Enum.reduce(
          @direction_list_fields,
          row,
          &normalize_direction_list_field(&2, &1, direction_aliases)
        )
      else
        row
      end

    Enum.reduce(@source_station_calendar_fields, row, fn field, acc ->
      normalize_source_station_calendar_field(acc, field, unavailable_aliases, direction_aliases)
    end)
  end

  def normalized_status_token(nil, _unavailable_aliases), do: nil

  def normalized_status_token(value, unavailable_aliases) when is_binary(value) do
    token = value |> String.trim() |> String.downcase() |> String.replace(~r/[\s-]+/, "_")
    if token in unavailable_aliases, do: "unavailable", else: token
  end

  def normalized_status_token(value, unavailable_aliases) when is_atom(value),
    do: value |> Atom.to_string() |> normalized_status_token(unavailable_aliases)

  def normalized_status_token(value, _unavailable_aliases), do: value

  @doc "The canonical direction token of `direction`, or `nil` when it has none."
  def normalize_direction(direction, direction_aliases \\ @provider_direction_aliases)

  def normalize_direction(direction, _direction_aliases) when direction in [nil, ""], do: nil

  def normalize_direction(direction, direction_aliases) do
    direction
    |> Encoding.identity_text()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      "uplink" -> "uplink"
      "downlink" -> "downlink"
      "tracking" -> "tracking"
      "health_check" -> "health_check"
      "nil" -> nil
      "" -> nil
      value -> Map.get(direction_aliases, value, value)
    end
  end

  defp nested_station_id(contact) do
    Enum.find_value(["ground_station", "station"], fn station_key ->
      case Map.get(contact, station_key) do
        %{} = station ->
          Enum.find_value(["ground_station_id", "station_id", "id"], fn identity_key ->
            Map.get(station, identity_key)
          end)

        _station ->
          nil
      end
    end)
  end

  defp normalize_status_field(row, field, unavailable_aliases) do
    case Map.fetch(row, field) do
      {:ok, value} when value in [nil, ""] ->
        row

      {:ok, value} ->
        Map.put(row, field, normalized_status_token(value, unavailable_aliases))

      :error ->
        row
    end
  end

  defp normalize_status_list_field(row, field, unavailable_aliases) do
    case Map.fetch(row, field) do
      {:ok, values} when is_list(values) ->
        values =
          values
          |> Enum.map(&normalized_status_token(&1, unavailable_aliases))
          |> Enum.reject(&(&1 in [nil, ""]))

        Map.put(row, field, values)

      {:ok, value} when value not in [nil, ""] ->
        Map.put(row, field, [normalized_status_token(value, unavailable_aliases)])

      _missing_or_empty ->
        row
    end
  end

  defp normalize_direction_list_field(row, field, direction_aliases) do
    case Map.fetch(row, field) do
      {:ok, values} when is_list(values) ->
        Map.put(
          row,
          field,
          values
          |> Enum.map(&normalize_direction(&1, direction_aliases))
          |> Enum.reject(&is_nil/1)
        )

      {:ok, value} when value not in [nil, ""] ->
        case normalize_direction(value, direction_aliases) do
          nil -> row
          direction -> Map.put(row, field, [direction])
        end

      _missing_or_empty ->
        row
    end
  end

  defp normalize_source_station_calendar_field(row, field, unavailable_aliases, direction_aliases) do
    normalize_source = fn
      %{} = source ->
        normalize_station_calendar_status_fields(source, unavailable_aliases, direction_aliases)

      value ->
        value
    end

    case Map.fetch(row, field) do
      {:ok, values} when is_list(values) ->
        Map.put(row, field, Enum.map(values, normalize_source))

      {:ok, value} ->
        Map.put(row, field, normalize_source.(value))

      :error ->
        row
    end
  end

  defp normalize_contact_time(contact, canonical_key, alternate_key) do
    case Encoding.numeric_or_nil(Map.get(contact, canonical_key)) ||
           Encoding.numeric_or_nil(Map.get(contact, alternate_key)) do
      value when is_number(value) -> Map.put(contact, canonical_key, value)
      _value -> contact
    end
  end

  defp normalize_numeric_fields(contact, fields) do
    Enum.reduce(fields, contact, fn field, acc ->
      with {:ok, value} <- Map.fetch(acc, field),
           number when is_number(number) <- Encoding.numeric_or_nil(value) do
        Map.put(acc, field, number)
      else
        _ -> acc
      end
    end)
  end

  # A row with a `direction` key keeps it (normalized); only rows without one take their
  # direction from `type`.
  defp normalize_contact_direction(%{"direction" => direction} = contact, aliases, _types) do
    case normalize_direction(direction, aliases) do
      nil -> contact
      direction -> Map.put(contact, "direction", direction)
    end
  end

  defp normalize_contact_direction(%{"type" => type} = contact, _aliases, type_directions) do
    if type in type_directions, do: Map.put(contact, "direction", type), else: contact
  end

  defp normalize_contact_direction(contact, _aliases, _type_directions), do: contact

  defp normalize_source_window(contact, false), do: contact

  defp normalize_source_window(contact, true) do
    case source_window_with_kind(contact) do
      {%{} = source_window, kind} ->
        source_window = normalize_source_window_payload(source_window)

        contact
        |> Map.put("source_window", source_window)
        |> put_new_present("source_window_id", source_window_id_value(source_window))
        |> put_new_present("source_window_type", source_window_type_value(source_window))
        |> put_new_present("source_window_type", kind)

      {nil, _kind} ->
        contact
        |> put_new_present("source_window_type", Map.get(contact, "source_window_kind"))
        |> put_new_present(
          "source_window_type",
          get_in(contact, ["metadata", "source_window_kind"])
        )
        |> put_new_present(
          "source_window_type",
          get_in(contact, ["activity_context", "source_window_kind"])
        )
    end
  end

  defp source_window_with_kind(%{"source_window" => %{} = source_window} = contact),
    do: {source_window, Map.get(contact, "source_window_kind")}

  defp source_window_with_kind(
         %{"metadata" => %{"source_window" => %{} = source_window}} = contact
       ),
       do: {source_window, get_in(contact, ["metadata", "source_window_kind"])}

  defp source_window_with_kind(
         %{"activity_context" => %{"source_window" => %{} = source_window}} = contact
       ),
       do: {source_window, get_in(contact, ["activity_context", "source_window_kind"])}

  defp source_window_with_kind(_contact), do: {nil, nil}

  defp normalize_source_window_payload(source_window) do
    source_window
    |> put_new_present("id", source_window_id_value(source_window))
    |> put_new_present("type", source_window_type_value(source_window))
  end

  defp source_window_id_value(%{} = source_window),
    do: Map.get(source_window, "id") || Map.get(source_window, "window_id")

  defp source_window_type_value(%{} = source_window) do
    Map.get(source_window, "type") || Map.get(source_window, "kind") ||
      Map.get(source_window, "window_type")
  end

  defp put_new_present(contact, _key, value) when value in [nil, ""], do: contact
  defp put_new_present(contact, key, value), do: Map.put_new(contact, key, value)

  defp normalize_throughput_model(contact, false), do: contact

  defp normalize_throughput_model(contact, true) do
    case Map.get(contact, "throughput_model") do
      %{} = model -> Map.put(contact, "throughput_model", Encoding.stringify_keys(model))
      _model -> contact
    end
  end
end
