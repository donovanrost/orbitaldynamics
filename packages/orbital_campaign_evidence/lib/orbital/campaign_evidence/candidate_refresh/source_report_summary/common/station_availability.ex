defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.StationAvailability do
  @moduledoc """
  Station availability reason counts read from quality gate rows and readiness gates.
  """

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.AvailabilityReasons

  @station_availability_reasons AvailabilityReasons.station_availability()

  @doc """
  A row's station availability reason counts, falling back to the station reasons
  recorded among its resource availability reason counts.
  """
  def row_reason_counts(%{} = row) do
    station_counts = row |> Map.get("station_availability_reason_counts") |> reason_counts()
    resource_counts = row |> Map.get("resource_availability_reason_counts") |> reason_counts()

    if station_counts == %{}, do: resource_counts, else: station_counts
  end

  @doc "Positive integer counts of station availability reasons, keyed by normalized reason."
  def reason_counts(%{} = counts) do
    Enum.reduce(counts, %{}, fn {reason, count}, acc ->
      reason = NormalizedToken.value(reason)

      if reason in @station_availability_reasons and is_integer(count) and count > 0 do
        Map.update(acc, reason, count, &(&1 + count))
      else
        acc
      end
    end)
  end

  def reason_counts(_counts), do: %{}
end
