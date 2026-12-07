defmodule Orbital.ReplanningEvidence.RealizedDownlinkEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.RealizedStatuses

  alias Orbital.{
    CampaignEvidence.DownlinkActivityNormalization,
    CampaignEvidence.ProviderResultValues,
    ReplanningEvidence.RepairRealizedState
  }

  alias Orbital.CampaignEvidence.ActivityMatching

  def events(mission_state, prior_plan) do
    planned_by_id = ActivityMatching.planned_activities_grouped_by_id(prior_plan)

    mission_state
    |> Map.get("realized_activities", [])
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.map(fn realized ->
      planned = unique_planned_downlink_activity(realized, planned_by_id) || %{}

      realized =
        planned
        |> Map.merge(realized)
        |> normalize_event_status()

      if DownlinkActivityNormalization.downlink?(realized) and gap_feedback?(realized) do
        realized
      end
    end)
    |> Enum.reject(&is_nil/1)
  end

  defp normalize_event_status(%{} = realized) do
    status =
      realized
      |> Map.get("status")
      |> Encoding.encode_value()
      |> RepairRealizedState.normalize_status_value()

    raw_realized_status =
      realized
      |> Map.get("realized_status")
      |> Encoding.encode_value()
      |> RepairRealizedState.normalize_status_value()

    {status, feedback_status, realized_status} =
      RepairRealizedState.activity_status(status, raw_realized_status)

    realized
    |> put_if_present("status", status)
    |> put_if_present("feedback_status", feedback_status)
    |> put_if_present("realized_status", realized_status)
  end

  defp gap_feedback?(%{"contact_result" => result} = realized) do
    case ProviderResultValues.success_value(result) do
      :failure -> true
      :success -> false
      :unknown -> realized |> Map.delete("contact_result") |> gap_feedback?()
    end
  end

  defp gap_feedback?(%{"realized_status" => status} = realized) do
    cond do
      status in RealizedStatuses.failure() -> true
      status in RealizedStatuses.completion() -> false
      true -> realized |> Map.delete("realized_status") |> gap_feedback?()
    end
  end

  defp gap_feedback?(%{"status" => status}) do
    status in RealizedStatuses.failure()
  end

  defp gap_feedback?(_realized), do: false

  defp unique_planned_downlink_activity(realized, planned_by_id) do
    ActivityMatching.unique_matching_activity_for_realized(
      realized,
      planned_by_id,
      ["downlink", "planned_contact", "contact"],
      &DownlinkActivityNormalization.downlink?/1
    )
  end

  defp put_if_present(map, _key, nil), do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)
end
