defmodule OrbitalDynamics.CampaignPlanner.OperatorReviewFeedbackRows do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def operational_timeline_rows(rows) do
    rows
    |> Enum.filter(&(&1["review_type"] == "operational_timeline_review"))
    |> Enum.map(&operational_timeline_row(&1))
  end

  def realized_feedback_rows(rows) do
    rows
    |> Enum.filter(&(&1["review_type"] == "realized_feedback"))
    |> Enum.map(&realized_feedback_row(&1))
  end

  def realized_feedback_type(row, source) do
    row["activity_type"] || source["activity_type"] || source["planned_type"] ||
      source["realized_type"] ||
      feedback_kind_activity_type(row["feedback_kind"] || source["feedback_kind"])
  end

  def operational_timeline_row(row) do
    row
    |> Map.get("source_operational_timeline", row)
    |> Encoding.stringify_keys()
    |> put_fallback(row, "activity_id")
    |> put_fallback(row, "id", "activity_id")
    |> put_fallback(row, "type", "activity_type")
    |> put_fallback(row, "activity_type")
    |> put_fallback(row, "timeline_id")
    |> put_fallback(row, "scenario_id")
    |> put_fallback(row, "ground_station_id")
    |> put_fallback(row, "station_id")
    |> put_fallback(row, "target_id")
    |> put_fallback(row, "status")
    |> put_operational_feedback_fallbacks(row)
    |> put_operational_timeline_integrity_fallbacks(row)
    |> put_feedback_weight_fallbacks(row)
    |> put_if_present(
      "_operator_review_invalid_activity_input",
      row["invalid_activity_input"]
    )
  end

  defp realized_feedback_row(row) do
    source =
      row
      |> Map.get("source_feedback", row)
      |> Encoding.stringify_keys()

    feedback_status = row["feedback_status"] || source["status"]
    realized_status = row["realized_status"] || source["realized_status"] || row["status"]

    source
    |> put_if_present("feedback_status", feedback_status)
    |> put_if_present("status", realized_status)
    |> put_fallback(row, "activity_id")
    |> put_fallback(row, "id", "activity_id")
    |> put_fallback(row, "timeline_id", "timeline_identity")
    |> put_fallback(row, "scenario_id")
    |> put_fallback(row, "ground_station_id")
    |> put_fallback(row, "ground_station_id", "planned_ground_station_id")
    |> put_fallback(row, "ground_station_id", "realized_ground_station_id")
    |> put_fallback(row, "target_id")
    |> put_fallback(row, "target_id", "planned_target_id")
    |> put_fallback(row, "target_id", "realized_target_id")
    |> put_operational_feedback_fallbacks(row)
    |> put_fallback(row, "completed_fraction")
    |> put_feedback_weight_fallbacks(row)
    |> put_if_present("type", realized_feedback_type(row, source))
    |> put_if_present("_operator_review_feedback_status", feedback_status)
    |> put_if_present(
      "_operator_review_match_strategy",
      row["match_strategy"] || source["match_strategy"]
    )
    |> put_if_present(
      "_operator_review_realized_match_count",
      row["realized_match_count"] || source["realized_match_count"]
    )
    |> put_if_present(
      "_operator_review_invalid_realized_feedback_input",
      row["invalid_realized_feedback_input"] || source["invalid_realized_feedback_input"]
    )
    |> put_if_present(
      "_operator_review_invalid_activity_input",
      row["invalid_activity_input"] || source["invalid_activity_input"]
    )
  end

  defp put_operational_feedback_fallbacks(source, row) do
    source
    |> put_fallback(row, "contact_success")
    |> put_fallback(row, "contact_success_factor")
    |> put_fallback(row, "contact_result")
    |> put_fallback(row, "observation_success")
    |> put_fallback(row, "observation_success_factor")
    |> put_fallback(row, "observation_result")
    |> put_fallback(row, "image_quality_score")
    |> put_fallback(row, "product_quality_score")
    |> put_fallback(row, "quality_score")
    |> put_fallback(row, "image_quality_status")
    |> put_fallback(row, "product_quality_status")
    |> put_fallback(row, "quality_status")
    |> put_fallback(row, "image_quality_source")
    |> put_fallback(row, "product_quality_source")
    |> put_fallback(row, "quality_source")
    |> put_fallback(row, "cloud_cover_fraction")
    |> put_fallback(row, "cloud_fraction")
    |> put_fallback(row, "cloud_cover")
    |> put_fallback(row, "blur_score")
    |> put_fallback(row, "image_blur_score")
    |> put_fallback(row, "sharpness_loss_fraction")
    |> put_fallback(row, "command_success")
    |> put_fallback(row, "command_success_factor")
    |> put_fallback(row, "command_result")
    |> put_fallback(row, "maneuver_success")
    |> put_fallback(row, "maneuver_success_factor")
    |> put_fallback(row, "maneuver_result")
    |> put_fallback(row, "execution_uncertainty")
    |> put_fallback(row, "execution_uncertainty_status")
    |> put_fallback(row, "timing_3sigma_s")
    |> put_fallback(row, "delta_v_3sigma_km_s")
    |> put_fallback(row, "delta_v_3sigma_magnitude_km_s")
    |> put_fallback(row, "execution_uncertainty_source")
    |> put_fallback(row, "actual_throughput_mb")
    |> put_fallback(row, "estimated_throughput_mb")
    |> put_fallback(row, "required_downlink_mb")
  end

  defp put_operational_timeline_integrity_fallbacks(source, row) do
    source
    |> put_fallback(row, "dependency_activity_ids")
    |> put_fallback(row, "dependency_timeline_ids")
    |> put_fallback(row, "exclusive_with_activity_ids")
    |> put_fallback(row, "exclusive_with_timeline_ids")
    |> put_fallback(row, "exclusivity_group")
    |> put_fallback(row, "missing_dependency_activity_ids")
    |> put_fallback(row, "missing_dependency_timeline_ids")
    |> put_fallback(row, "dependency_cycle_activity_ids")
    |> put_fallback(row, "dependency_cycle_timeline_ids")
    |> put_fallback(row, "dependency_order_violation_activity_ids")
    |> put_fallback(row, "dependency_order_violation_timeline_ids")
    |> put_fallback(row, "exclusivity_violation_activity_ids")
    |> put_fallback(row, "exclusivity_violation_timeline_ids")
    |> put_fallback(row, "exclusivity_violation_group")
  end

  defp put_feedback_weight_fallbacks(source, row) do
    source
    |> put_fallback(row, "feedback_weight")
    |> put_fallback(row, "feedback_weight_source")
    |> put_fallback(row, "feedback_sample_weight")
    |> put_fallback(row, "feedback_sample_weight_source")
    |> put_fallback(row, "sample_weight")
    |> put_fallback(row, "sample_weight_source")
    |> put_fallback(row, "confidence_weight")
    |> put_fallback(row, "confidence_weight_source")
  end

  defp feedback_kind_activity_type("observation"), do: "observe"
  defp feedback_kind_activity_type("contact"), do: "contact"
  defp feedback_kind_activity_type("command"), do: "command"
  defp feedback_kind_activity_type("maneuver"), do: "maneuver"
  defp feedback_kind_activity_type(_kind), do: nil

  defp put_fallback(source, row, field, row_field \\ nil),
    do: put_operator_review_row_fallback(source, row, field, row_field)

  defp put_operator_review_row_fallback(source, row, field, row_field) do
    row_field = row_field || field

    case Map.get(source, field) do
      value when value in [nil, ""] -> put_if_present(source, field, row[row_field])
      _value -> source
    end
  end

  defp put_if_present(map, _key, value) when value in [nil, ""], do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)
end
