defmodule OrbitalDynamics.CampaignPlanner.OperatorReviewOperationalFeedback do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.{
    CommandWindowOperationalFeedback,
    ContactThroughputFields,
    FeedbackNumericValues,
    ManeuverReviewOperationalFeedback,
    ObservationQualityValues,
    OperatorReviewFeedbackRows,
    RealizedActivitySuccessValues,
    RealizedDownlinkDemandFeedback,
    RealizedFeedbackAggregation,
    RealizedFeedbackRows
  }

  def from_rows(rows) do
    operational_timeline_rows = OperatorReviewFeedbackRows.operational_timeline_rows(rows)
    realized_feedback_rows = OperatorReviewFeedbackRows.realized_feedback_rows(rows)

    from_rows(rows, operational_timeline_rows, realized_feedback_rows)
  end

  def from_rows(rows, operational_timeline_rows, realized_feedback_rows) do
    row_sets = row_sets(rows, operational_timeline_rows, realized_feedback_rows)

    row_sets.contact
    |> from_contact_observation_rows(row_sets.observation)
    |> Map.merge(CommandWindowOperationalFeedback.from_rows(row_sets.command))
    |> Map.merge(ManeuverReviewOperationalFeedback.from_rows(row_sets.maneuver))
  end

  def from_contact_observation_rows(contact_rows, observation_rows) do
    %{
      "contact_success_rate" =>
        RealizedFeedbackAggregation.station_average(
          contact_rows,
          &operational_timeline_contact_success_value/1
        ),
      "observation_success_rate" =>
        RealizedFeedbackAggregation.target_average(
          observation_rows,
          &operational_timeline_observation_success_value/1
        ),
      "image_quality_score" =>
        RealizedFeedbackAggregation.target_average(
          observation_rows,
          &ObservationQualityValues.image_quality_score/1
        ),
      "image_quality_status" =>
        RealizedFeedbackAggregation.target_text(
          observation_rows,
          &ObservationQualityValues.image_quality_status/1
        ),
      "image_quality_source" =>
        RealizedFeedbackAggregation.target_text(
          observation_rows,
          &ObservationQualityValues.image_quality_source/1
        ),
      "cloud_cover_fraction" =>
        RealizedFeedbackAggregation.target_average(
          observation_rows,
          &ObservationQualityValues.cloud_cover_fraction/1
        ),
      "blur_score" =>
        RealizedFeedbackAggregation.target_average(
          observation_rows,
          &ObservationQualityValues.blur_score/1
        ),
      "station_throughput_factor" =>
        RealizedFeedbackAggregation.station_average(
          contact_rows,
          &ContactThroughputFields.station_throughput_value/1
        ),
      "downlink_demand_mb" => RealizedDownlinkDemandFeedback.station_feedback(contact_rows)
    }
  end

  defp row_sets(rows, operational_timeline_rows, realized_feedback_rows) do
    timeline_and_realized_rows = operational_timeline_rows ++ realized_feedback_rows

    %{
      contact:
        Enum.filter(timeline_and_realized_rows, &RealizedFeedbackRows.operator_review_contact?/1),
      observation:
        Enum.filter(
          timeline_and_realized_rows,
          &RealizedFeedbackRows.operator_review_observation?/1
        ),
      command:
        rows
        |> CommandWindowOperationalFeedback.operator_review_rows()
        |> Kernel.++(
          Enum.filter(operational_timeline_rows, &RealizedFeedbackRows.operator_review_command?/1)
        )
        |> Kernel.++(
          Enum.filter(realized_feedback_rows, &RealizedFeedbackRows.operator_review_command?/1)
        ),
      maneuver:
        rows
        |> ManeuverReviewOperationalFeedback.operator_review_rows()
        |> Kernel.++(
          Enum.filter(
            operational_timeline_rows,
            &RealizedFeedbackRows.operator_review_maneuver?/1
          )
        )
        |> Kernel.++(
          Enum.filter(realized_feedback_rows, &RealizedFeedbackRows.operator_review_maneuver?/1)
        )
    }
  end

  defp operational_timeline_contact_success_value(row) do
    case FeedbackNumericValues.unit_interval_number_or_nil(row["contact_success_factor"]) do
      value when is_number(value) -> value
      _value -> RealizedActivitySuccessValues.contact(row)
    end
  end

  defp operational_timeline_observation_success_value(row) do
    case FeedbackNumericValues.unit_interval_number_or_nil(row["observation_success_factor"]) do
      value when is_number(value) -> value
      _value -> RealizedActivitySuccessValues.observation(row)
    end
  end
end
