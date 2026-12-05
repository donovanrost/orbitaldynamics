defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingAssessment do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues
  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingConditionFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingConditionSeverity
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingEclipseFields

  def observation_lighting_factor(row) do
    overlap_fraction = eclipse_overlap_fraction(row)

    factor =
      cond do
        is_number(overlap_fraction) and overlap_fraction > 0.0 ->
          1.0 - FeedbackNumericValues.clamp_unit_interval(overlap_fraction)

        ScalarValues.positive_number?(eclipse_overlap_s(row)) ->
          lighting_condition_factor(realized_lighting_condition(row)) ||
            lighting_condition_factor(lighting_condition_detail(row)) ||
            0.5

        factor = lighting_condition_factor(realized_lighting_condition(row)) ->
          factor

        factor = lighting_condition_factor(lighting_condition_detail(row)) ->
          factor

        true ->
          1.0
      end

    FeedbackNumericValues.clamp_unit_interval(factor)
  end

  def observation_lighting_evidence?(row) do
    is_number(eclipse_overlap_fraction(row)) or
      is_number(eclipse_overlap_s(row)) or
      realized_lighting_condition(row) not in [nil, ""] or
      lighting_condition_detail(row) not in [nil, ""]
  end

  def observation_lighting_reasons(row) do
    overlap_fraction = eclipse_overlap_fraction(row)
    overlap_s = eclipse_overlap_s(row)
    realized_condition = realized_lighting_condition(row)
    detail = lighting_condition_detail(row)

    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_observation_lighting")
    |> maybe_append_reason(
      lighting_condition_match_status(row) == "mismatch",
      "lighting_condition_mismatch"
    )
    |> maybe_append_reason(
      is_number(overlap_fraction) and overlap_fraction > 0.0,
      "eclipse_overlap_fraction_positive"
    )
    |> maybe_append_reason(
      ScalarValues.positive_number?(overlap_s),
      "eclipse_overlap_duration_positive"
    )
    |> maybe_append_reason(
      lighting_condition_factor(realized_condition) not in [nil, 1.0],
      "lighting_condition_#{realized_condition}"
    )
    |> maybe_append_reason(
      lighting_condition_factor(detail) not in [nil, 1.0],
      "lighting_detail_#{detail}"
    )
    |> Enum.reverse()
  end

  def eclipse_overlap_fraction(row) do
    TimelineDiffObservationLightingEclipseFields.eclipse_overlap_fraction(row)
  end

  def eclipse_overlap_s(row) do
    TimelineDiffObservationLightingEclipseFields.eclipse_overlap_s(row)
  end

  defp lighting_condition_match_status(row) do
    TimelineDiffObservationLightingConditionFields.lighting_condition_match_status(row)
  end

  defp realized_lighting_condition(row) do
    TimelineDiffObservationLightingConditionFields.realized_lighting_condition(row)
  end

  defp lighting_condition_detail(row) do
    TimelineDiffObservationLightingConditionFields.lighting_condition_detail(row)
  end

  defp lighting_condition_factor(status) when is_binary(status) do
    TimelineDiffObservationLightingConditionSeverity.factor(status)
  end

  defp lighting_condition_factor(_status), do: nil

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, _condition, _reason), do: reasons
end
