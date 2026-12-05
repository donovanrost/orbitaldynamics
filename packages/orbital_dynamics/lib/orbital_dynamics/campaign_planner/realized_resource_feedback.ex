defmodule OrbitalDynamics.CampaignPlanner.RealizedResourceFeedback do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization

  def margin_feedback(realized_activities) do
    realized_activities
    |> Enum.reduce(%{}, fn activity, feedback ->
      spacecraft_id = spacecraft_id(activity)
      margins = activity_resource_margins(activity)

      if spacecraft_id in [nil, ""] or margins == %{} do
        feedback
      else
        Map.update(feedback, spacecraft_id, margins, &merge_margin_feedback(&1, margins))
      end
    end)
  end

  def availability_feedback(realized_activities) do
    realized_activities
    |> Enum.reduce(%{}, fn activity, feedback ->
      spacecraft_id = spacecraft_id(activity)
      availability = activity_resource_availability(activity)

      if spacecraft_id in [nil, ""] or availability == %{} do
        feedback
      else
        Map.update(
          feedback,
          spacecraft_id,
          availability,
          &merge_availability_feedback(&1, availability)
        )
      end
    end)
  end

  def activity_resource_margins(activity) do
    activity
    |> normalize_resource_margin_aliases()
    |> Map.take([
      "fuel_margin",
      "power_margin",
      "storage_margin",
      "downlink_margin",
      "thermal_margin_c",
      "battery_capacity_wh",
      "battery_energy_used_wh",
      "battery_state_of_charge"
    ])
    |> Enum.filter(fn {_field, value} -> is_number(value) end)
    |> Map.new(fn {field, value} -> {field, value * 1.0} end)
  end

  defp merge_margin_feedback(existing, incoming) do
    Map.merge(existing, incoming, fn field, current, candidate ->
      merge_margin_value(field, current, candidate)
    end)
  end

  defp merge_margin_value("battery_energy_used_wh", current, candidate),
    do: max(current, candidate)

  defp merge_margin_value(_field, current, candidate), do: min(current, candidate)

  def activity_resource_availability(activity) do
    activity
    |> normalize_resource_availability_aliases()
    |> Map.take([
      "payload_available",
      "antenna_available",
      "degraded",
      "spacecraft_available",
      "spacecraft_availability",
      "mode",
      "incompatible_activity_types",
      "suppressed_activity_types"
    ])
    |> Enum.reject(fn
      {_field, nil} -> true
      {_field, ""} -> true
      {_field, []} -> true
      {_field, _value} -> false
    end)
    |> Map.new()
  end

  defp merge_availability_feedback(existing, incoming) do
    Map.merge(existing, incoming, fn
      field, current, candidate when field in ["payload_available", "antenna_available"] ->
        current != false and candidate != false

      field, current, candidate
      when field in ["spacecraft_available", "spacecraft_availability"] ->
        current != false and candidate != false

      "degraded", current, candidate ->
        truthy?(current) or truthy?(candidate)

      field, current, candidate
      when field in ["incompatible_activity_types", "suppressed_activity_types"] ->
        merge_string_lists(current, candidate)

      "mode", current, candidate ->
        degraded_mode_preference(current, candidate)

      _field, _current, candidate ->
        candidate
    end)
  end

  defp merge_string_lists(current, candidate) do
    [current, candidate]
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp degraded_mode_preference(current, candidate) do
    Enum.find(
      [current, candidate],
      &(Encoding.encode_value(&1) in ["safe", "degraded", "degraded_mode"])
    ) ||
      candidate ||
      current
  end

  def spacecraft_id(activity) do
    [
      Map.get(activity, "spacecraft_id"),
      Map.get(activity, "scenario_id"),
      Map.get(activity, "resource_id"),
      get_in(activity, ["metadata", "spacecraft_id"]),
      get_in(activity, ["provenance", "spacecraft_id"])
    ]
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp normalize_resource_margin_aliases(value) do
    Normalization.normalize_resource_margin_aliases(value)
  end

  defp normalize_resource_availability_aliases(value) do
    Normalization.normalize_resource_availability_aliases(value)
  end

  defp truthy?(value),
    do: Normalization.resource_availability_boolean_value(value) == true
end
