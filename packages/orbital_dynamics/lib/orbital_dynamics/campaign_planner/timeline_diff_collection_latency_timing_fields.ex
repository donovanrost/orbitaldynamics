defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatencyTimingFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatencyDeliveryFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatencyDurationFields

  def gap?(row) do
    latency_gap = gap_s(row)
    max_latency_s = max_s(row)
    planned_latency_s = planned_s(row)
    status = status(row)

    ScalarValues.positive_number?(latency_gap) or
      (is_number(max_latency_s) and is_number(planned_latency_s) and
         planned_latency_s > max_latency_s) or
      status in ["late", "missed", "failed", "unmet", "unsatisfied", "violated", "breached"]
  end

  def max_s(row) do
    TimelineDiffCollectionLatencyDurationFields.max_s(row)
  end

  def planned_s(row) do
    TimelineDiffCollectionLatencyDurationFields.planned_s(row)
  end

  def gap_s(row) do
    TimelineDiffCollectionLatencyDurationFields.gap_s(row)
  end

  def status(row) do
    TimelineDiffCollectionLatencyDeliveryFields.status(row)
  end

  def window_start_s(row) do
    TimelineDiffCollectionLatencyDeliveryFields.window_start_s(row)
  end

  def deadline_s(row) do
    TimelineDiffCollectionLatencyDeliveryFields.deadline_s(row)
  end

  def reasons(row) do
    latency_gap_s = gap_s(row)
    max_latency_s = max_s(row)
    planned_latency_s = planned_s(row)
    status = status(row)

    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_collection_latency")
    |> maybe_append_reason(
      ScalarValues.positive_number?(latency_gap_s),
      "collection_latency_gap"
    )
    |> maybe_append_reason(
      is_number(max_latency_s) and is_number(planned_latency_s) and
        planned_latency_s > max_latency_s,
      "timeline_diff_collection_latency_limit_exceeded"
    )
    |> maybe_append_reason(status not in [nil, ""], "collection_latency_status_#{status}")
    |> Enum.reverse()
  end

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, _condition, _reason), do: reasons
end
