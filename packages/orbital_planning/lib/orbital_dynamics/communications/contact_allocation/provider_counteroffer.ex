defmodule OrbitalDynamics.Communications.ContactAllocation.ProviderCounteroffer do
  @moduledoc false

  alias OrbitalDynamics.Artifact.Encoding

  @fields ~w(
    provider_counteroffer_id
    provider_counteroffer_status
    provider_counteroffer_negotiation_state
    provider_counteroffer_reason_code
    provider_counteroffer_cost_delta
    provider_counteroffer_lock_deadline_s
    provider_counteroffer_starts_at_s
    provider_counteroffer_ends_at_s
    provider_counteroffer_start_delta_s
    provider_counteroffer_end_delta_s
    provider_counteroffer_duration_delta_s
  )

  def fields, do: @fields

  def context(row) do
    if context_present?(row) do
      @fields
      |> Enum.reduce(%{}, fn field, context ->
        put_value(context, field, value(row, field))
      end)
      |> put_value("provider_counteroffer_start_delta_s", start_delta(row))
      |> put_value("provider_counteroffer_end_delta_s", end_delta(row))
      |> put_value("provider_counteroffer_duration_delta_s", duration_delta(row))
      |> Encoding.compact_map()
    else
      %{}
    end
  end

  defp context_present?(row) do
    row["required_operator_action"] == "review_provider_counteroffer" or
      Enum.any?(@fields, fn field ->
        context_value_present?(field, value(row, field))
      end)
  end

  defp value(row, field), do: source_value(row, field)
  defp source_value(source, field), do: source_value(source, field, 0)

  defp source_value(source, field, depth) when is_map(source) and depth < 4 do
    [
      source[field],
      source_value(source["source_station_calendar_entry"], field, depth + 1)
      | source_station_calendar_overlap_values(source, field, depth + 1)
    ]
    |> Enum.find(&value_present?/1)
  end

  defp source_value(_source, _field, _depth), do: nil

  defp source_station_calendar_overlap_values(
         %{"source_station_calendar_overlaps" => overlaps},
         field,
         depth
       )
       when is_list(overlaps),
       do: Enum.map(overlaps, &source_value(&1, field, depth))

  defp source_station_calendar_overlap_values(
         %{"source_station_calendar_overlaps" => overlap},
         field,
         depth
       ),
       do: [source_value(overlap, field, depth)]

  defp source_station_calendar_overlap_values(_row, _field, _depth), do: []

  defp start_delta(row) do
    value(row, "provider_counteroffer_start_delta_s") ||
      numeric_delta(value(row, "provider_counteroffer_starts_at_s"), row["starts_at_s"])
  end

  defp end_delta(row) do
    value(row, "provider_counteroffer_end_delta_s") ||
      numeric_delta(value(row, "provider_counteroffer_ends_at_s"), row["ends_at_s"])
  end

  defp duration_delta(row) do
    value(row, "provider_counteroffer_duration_delta_s") ||
      derived_duration_delta(row)
  end

  defp derived_duration_delta(row) do
    with start when is_number(start) <- Encoding.numeric_or_nil(row["starts_at_s"]),
         finish when is_number(finish) <- Encoding.numeric_or_nil(row["ends_at_s"]),
         counter_start when is_number(counter_start) <-
           Encoding.numeric_or_nil(value(row, "provider_counteroffer_starts_at_s")),
         counter_finish when is_number(counter_finish) <-
           Encoding.numeric_or_nil(value(row, "provider_counteroffer_ends_at_s")) do
      counter_finish - counter_start - (finish - start)
    else
      _value -> nil
    end
  end

  defp numeric_delta(value, base_value) do
    with value when is_number(value) <- Encoding.numeric_or_nil(value),
         base_value when is_number(base_value) <- Encoding.numeric_or_nil(base_value) do
      value - base_value
    else
      _value -> nil
    end
  end

  defp put_value(context, _field, value) when value in [nil, "", [], %{}], do: context
  defp put_value(context, field, value), do: Map.put(context, field, value)

  defp value_present?(value), do: value not in [nil, "", [], %{}]

  defp context_value_present?("provider_counteroffer_negotiation_state", value),
    do: value_present?(value) and stringify(value) != "unknown"

  defp context_value_present?(_field, value), do: value_present?(value)

  defp stringify(value) when is_atom(value), do: Atom.to_string(value)
  defp stringify(value), do: value
end
