defmodule Orbital.ReplanningEvidence.RealizedDownlinkDemandFeedback do
  @moduledoc false

  alias Orbital.CampaignEvidence.RealizedStatuses

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    ReplanningEvidence.ContactThroughputFields,
    CampaignEvidence.DownlinkActivityNormalization,
    ReplanningEvidence.FeedbackNumericValues,
    CampaignEvidence.ProviderResultValues,
    ReplanningEvidence.RealizedFeedbackWeights,
    CampaignEvidence.ScalarValues
  }

  def observation_feedback(activities) do
    demand_mb =
      activities
      |> Enum.map(fn activity ->
        case {observation_mb(activity), usable_weight(activity)} do
          {value, weight} when is_number(value) and value > 0.0 and is_number(weight) ->
            value * weight

          _value ->
            nil
        end
      end)
      |> Enum.reject(&is_nil/1)
      |> Enum.sum()

    if demand_mb > 0.0, do: %{"default" => demand_mb}, else: %{}
  end

  def observation_sources(activities) do
    activities
    |> Enum.reduce(%{}, fn activity, sources ->
      case {observation_mb(activity), usable_weight(activity)} do
        {value, weight} when is_number(value) and value > 0.0 and is_number(weight) ->
          weighted_value = value * weight
          activity_sources = demand_sources(activity, "observation")

          if weighted_value > 0.0 and activity_sources != [] do
            Map.update(sources, "default", activity_sources, fn existing ->
              merge_source_values(existing, activity_sources)
            end)
          else
            sources
          end

        _value ->
          sources
      end
    end)
  end

  def observation_mb(activity) do
    actual_data_volume_mb =
      first_numeric_activity_value(
        activity,
        [
          "actual_data_volume_mb",
          "actual_storage_mb",
          "actual_downlink_mb",
          "delivered_data_mb",
          "received_data_mb"
        ]
      )

    planned_data_volume_mb =
      first_numeric_activity_value(
        activity,
        [
          "planned_data_volume_mb",
          "data_volume_mb",
          "estimated_data_volume_mb",
          "estimated_storage_mb",
          "estimated_downlink_mb"
        ]
      )

    completed_fraction = unit_interval_number_or_nil(activity["completed_fraction"])

    cond do
      is_number(actual_data_volume_mb) ->
        max(actual_data_volume_mb, 0.0)

      is_number(planned_data_volume_mb) and is_number(completed_fraction) ->
        max(planned_data_volume_mb, 0.0) * completed_fraction

      true ->
        nil
    end
  end

  def station_feedback(activities) do
    activities
    |> Enum.reduce(%{}, fn activity, demands ->
      if downlink_activity?(activity) do
        station_id = Map.get(activity, "ground_station_id") || Map.get(activity, "station_id")

        case {realized_mb(activity), usable_weight(activity)} do
          {demand_mb, weight}
          when is_number(demand_mb) and demand_mb > 0.0 and is_number(weight) ->
            weighted_demand_mb = demand_mb * weight

            if weighted_demand_mb > 0.0 do
              Map.update(
                demands,
                station_id || "default",
                weighted_demand_mb,
                &(&1 + weighted_demand_mb)
              )
            else
              demands
            end

          _demand ->
            demands
        end
      else
        demands
      end
    end)
    |> Enum.sort_by(fn {station_id, _demand_mb} -> station_id end)
    |> Map.new()
  end

  def station_sources(activities) do
    activities
    |> Enum.reduce(%{}, fn activity, sources ->
      if downlink_activity?(activity) do
        station_id = Map.get(activity, "ground_station_id") || Map.get(activity, "station_id")

        case {realized_mb(activity), usable_weight(activity)} do
          {demand_mb, weight}
          when is_number(demand_mb) and demand_mb > 0.0 and is_number(weight) ->
            weighted_demand_mb = demand_mb * weight
            activity_sources = demand_sources(activity, "contact")

            if weighted_demand_mb > 0.0 and activity_sources != [] do
              Map.update(sources, station_id || "default", activity_sources, fn existing ->
                merge_source_values(existing, activity_sources)
              end)
            else
              sources
            end

          _demand ->
            sources
        end
      else
        sources
      end
    end)
    |> Enum.sort_by(fn {station_id, _sources} -> station_id end)
    |> Map.new()
  end

  def demand_sources(activity, kind) do
    [
      primary_source(activity, kind),
      activity["realized_activity_id"] &&
        "mission_state.realized_activities.realized_activity:#{activity["realized_activity_id"]}"
    ]
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def realized_mb(%{"required_downlink_mb" => raw_required_downlink_mb} = activity) do
    case ScalarValues.numeric_or_nil(raw_required_downlink_mb) do
      required_downlink_mb when is_number(required_downlink_mb) and required_downlink_mb > 0.0 ->
        contact_shortfall(activity, required_downlink_mb)

      _required_downlink_mb ->
        nil
    end
  end

  def realized_mb(_activity), do: nil

  def merge_feedback(left, right) do
    Map.merge(left, right, fn _key, left_value, right_value -> left_value + right_value end)
  end

  def merge_source_feedback(left, right) do
    Map.merge(left, right, fn _key, left_sources, right_sources ->
      merge_source_values(left_sources, right_sources)
    end)
  end

  def merge_source_values(left, right) do
    left
    |> List.wrap()
    |> Kernel.++(List.wrap(right))
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp contact_shortfall(activity, required_downlink_mb) do
    actual_throughput_mb = actual_contact_throughput_mb(activity)
    completed_fraction = unit_interval_number_or_nil(activity["completed_fraction"])

    cond do
      is_number(actual_throughput_mb) ->
        max(required_downlink_mb - actual_throughput_mb, 0.0)

      is_number(completed_fraction) ->
        required_downlink_mb * (1.0 - completed_fraction)

      provider_downlink_failure_result?(activity) ->
        required_downlink_mb

      provider_downlink_success_result?(activity) ->
        nil

      activity["realized_status"] in ["delayed", "partial" | RealizedStatuses.failure()] ->
        required_downlink_mb

      activity["realized_status"] in RealizedStatuses.completion() ->
        nil

      activity["status"] in ["delayed", "partial" | RealizedStatuses.failure()] ->
        required_downlink_mb

      activity["contact_success"] == false ->
        required_downlink_mb

      true ->
        nil
    end
  end

  defp primary_source(activity, kind) do
    case activity["id"] || activity["activity_id"] do
      id when id not in [nil, ""] ->
        "mission_state.realized_activities.#{kind}.required_downlink_mb:#{id}"

      _id ->
        nil
    end
  end

  defp downlink_activity?(activity),
    do: DownlinkActivityNormalization.downlink?(activity)

  defp usable_weight(activity),
    do: RealizedFeedbackWeights.usable(activity)

  defp first_numeric_activity_value(activity, keys) do
    FeedbackNumericValues.first_numeric_activity_value(
      activity,
      keys
    )
  end

  defp unit_interval_number_or_nil(value) do
    FeedbackNumericValues.unit_interval_number_or_nil(value)
  end

  defp actual_contact_throughput_mb(activity) do
    ContactThroughputFields.actual_contact_throughput_mb(activity)
  end

  defp provider_downlink_failure_result?(%{"contact_result" => result}),
    do: ProviderResultValues.success_value(result) == :failure

  defp provider_downlink_failure_result?(_activity), do: false

  defp provider_downlink_success_result?(%{"contact_result" => result}),
    do: ProviderResultValues.success_value(result) == :success

  defp provider_downlink_success_result?(_activity), do: false
end
