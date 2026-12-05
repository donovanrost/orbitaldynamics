defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingAssessment do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingStatusClassification

  def factor(row) do
    cond do
      pointing_mismatch?(row) ->
        0.0

      pointing_failure_status?(TimelineDiffObservationPointingFields.pointing_status(row)) or
          pointing_failure_status?(TimelineDiffObservationPointingFields.attitude_status(row)) ->
        0.0

      pointing_degraded_status?(TimelineDiffObservationPointingFields.pointing_status(row)) or
          pointing_degraded_status?(TimelineDiffObservationPointingFields.attitude_status(row)) ->
        0.5

      true ->
        1.0
    end
  end

  def reasons(row) do
    pointing_status = TimelineDiffObservationPointingFields.pointing_status(row)
    attitude_status = TimelineDiffObservationPointingFields.attitude_status(row)

    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_observation_pointing")
    |> maybe_append_reason(
      match_status(row, "pointing_target_match_status") == "mismatch",
      "pointing_target_mismatch"
    )
    |> maybe_append_reason(
      match_status(row, "pointing_mode_match_status") == "mismatch",
      "pointing_mode_mismatch"
    )
    |> maybe_append_reason(
      match_status(row, "attitude_target_match_status") == "mismatch",
      "attitude_target_mismatch"
    )
    |> maybe_append_reason(
      match_status(row, "attitude_mode_match_status") == "mismatch",
      "attitude_mode_mismatch"
    )
    |> maybe_append_reason(
      pointing_failure_status?(pointing_status) or pointing_degraded_status?(pointing_status),
      "pointing_status_#{pointing_status}"
    )
    |> maybe_append_reason(
      pointing_failure_status?(attitude_status) or pointing_degraded_status?(attitude_status),
      "attitude_status_#{attitude_status}"
    )
    |> Enum.reverse()
  end

  defp pointing_mismatch?(row) do
    Enum.any?(
      [
        match_status(row, "pointing_target_match_status"),
        match_status(row, "pointing_mode_match_status"),
        match_status(row, "attitude_target_match_status"),
        match_status(row, "attitude_mode_match_status")
      ],
      &(&1 == "mismatch")
    )
  end

  defp match_status(row, field) do
    TimelineDiffObservationPointingFields.match_status(row, field)
  end

  defp pointing_failure_status?(status),
    do: TimelineDiffObservationPointingStatusClassification.failure?(status)

  defp pointing_degraded_status?(status),
    do: TimelineDiffObservationPointingStatusClassification.degraded?(status)

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, _condition, _reason), do: reasons
end
