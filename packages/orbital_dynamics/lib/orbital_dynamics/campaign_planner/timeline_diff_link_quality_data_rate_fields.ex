defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityDataRateFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityDataRateLookupFields

  def planned_data_rate_mbps(row) do
    TimelineDiffLinkQualityDataRateLookupFields.planned_data_rate_mbps(row)
  end

  def realized_data_rate_mbps(row) do
    TimelineDiffLinkQualityDataRateLookupFields.realized_data_rate_mbps(row)
  end

  def link_profile_data_rate_mbps(row) do
    realized_data_rate_mbps(row) || planned_data_rate_mbps(row)
  end

  def data_rate_delta_mbps(row) do
    planned = planned_data_rate_mbps(row)
    realized = realized_data_rate_mbps(row)

    if is_number(planned) and is_number(realized), do: realized - planned
  end

  def data_rate_match_status(row) do
    planned = planned_data_rate_mbps(row)
    realized = realized_data_rate_mbps(row)

    cond do
      not is_number(planned) and not is_number(realized) -> nil
      not is_number(planned) -> "realized_only"
      not is_number(realized) -> "planned_only"
      abs(realized - planned) <= 1.0e-9 -> "matched"
      true -> "mismatch"
    end
  end
end
