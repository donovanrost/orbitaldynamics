defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityAssessment do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityTelemetryFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityFields

  def link_quality_gap?(row) do
    link_quality_failure?(row) or link_profile_mismatch?(row)
  end

  def link_quality_reasons(row) do
    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_link_quality")
    |> maybe_append_reason(
      TimelineDiffLinkQualityTelemetryFields.carrier_lock(row) == false,
      "carrier_lock_lost"
    )
    |> maybe_append_reason(
      TimelineDiffLinkQualityTelemetryFields.symbol_lock(row) == false,
      "symbol_lock_lost"
    )
    |> maybe_append_reason(
      negative_link_margin?(TimelineDiffLinkQualityTelemetryFields.link_margin_db(row)),
      "negative_link_margin"
    )
    |> maybe_append_reason(
      link_quality_failure_status?(
        TimelineDiffLinkQualityTelemetryFields.link_quality_status(row)
      ),
      "link_quality_status_#{TimelineDiffLinkQualityTelemetryFields.link_quality_status(row)}"
    )
    |> maybe_append_reason(link_profile_mismatch?(row), "link_profile_mismatch")
    |> Kernel.++(Enum.map(link_profile_mismatch_fields(row), &"#{&1}_mismatch"))
    |> Enum.reverse()
  end

  def link_profile_mismatch_fields(row) do
    string_mismatches =
      ["link_protocol", "frequency_band", "modulation", "coding_scheme", "polarization"]
      |> Enum.filter(
        &(TimelineDiffLinkQualityFields.link_profile_match_status(row, &1) ==
            "mismatch")
      )

    if TimelineDiffLinkQualityFields.data_rate_match_status(row) == "mismatch" do
      string_mismatches ++ ["data_rate"]
    else
      string_mismatches
    end
  end

  defp link_quality_failure?(row) do
    TimelineDiffLinkQualityTelemetryFields.carrier_lock(row) == false or
      TimelineDiffLinkQualityTelemetryFields.symbol_lock(row) == false or
      negative_link_margin?(TimelineDiffLinkQualityTelemetryFields.link_margin_db(row)) or
      link_quality_failure_status?(
        TimelineDiffLinkQualityTelemetryFields.link_quality_status(row)
      )
  end

  defp link_profile_mismatch?(row) do
    link_profile_mismatch_fields(row) != []
  end

  defp link_quality_failure_status?(status) when is_binary(status) do
    status in [
      "below_threshold",
      "degraded",
      "failed",
      "failure",
      "link_failed",
      "lock_lost",
      "low_margin",
      "lost_lock",
      "no_lock",
      "poor",
      "unusable"
    ]
  end

  defp link_quality_failure_status?(_status), do: false

  defp negative_link_margin?(value), do: is_number(value) and value < 0.0

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, false, _reason), do: reasons
end
