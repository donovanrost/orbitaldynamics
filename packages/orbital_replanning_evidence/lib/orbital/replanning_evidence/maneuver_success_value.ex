defmodule Orbital.ReplanningEvidence.ManeuverSuccessValue do
  @moduledoc false

  alias Orbital.{
    ReplanningEvidence.FeedbackNumericValues,
    CampaignEvidence.ProviderResultValues,
    CampaignEvidence.RealizedStatuses,
    CampaignEvidence.ScalarValues
  }

  def value(%{} = activity) do
    cond do
      Map.has_key?(activity, "maneuver_success") ->
        maneuver_success_field_value(activity)

      Map.has_key?(activity, "maneuver_result") ->
        maneuver_result_field_value(activity)

      true ->
        status_field_value(activity, "realized_status") ||
          status_field_value(activity, "status")
    end
  end

  def value(_activity), do: nil

  defp maneuver_success_field_value(activity) do
    case ScalarValues.json_boolean_value(activity["maneuver_success"]) do
      bool when is_boolean(bool) -> if(bool, do: 1.0, else: 0.0)
      nil -> activity |> Map.delete("maneuver_success") |> value()
    end
  end

  defp maneuver_result_field_value(activity) do
    case ProviderResultValues.success_value(activity["maneuver_result"]) do
      :failure -> 0.0
      :success -> FeedbackNumericValues.completed_fraction_success_value(activity, 1.0)
      :unknown -> activity |> Map.delete("maneuver_result") |> value()
    end
  end

  defp status_field_value(activity, field) do
    status = Map.get(activity, field)

    cond do
      status in RealizedStatuses.failure() ->
        0.0

      status == "partial" ->
        FeedbackNumericValues.completed_fraction_success_value(activity, 0.5)

      status == "delayed" ->
        0.5

      status in RealizedStatuses.completion() ->
        FeedbackNumericValues.completed_fraction_success_value(activity, 1.0)

      true ->
        nil
    end
  end
end
