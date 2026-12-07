defmodule Orbital.ReplanningEvidence.RealizedFeedbackPressureEvents do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    CampaignEvidence.ActivityTiming,
    ReplanningEvidence.CommandWindowOperationalFeedback,
    ReplanningEvidence.ContactThroughputFields,
    ReplanningEvidence.FeedbackNumericValues,
    ReplanningEvidence.ManeuverReviewExecutionUncertainty,
    ReplanningEvidence.ManeuverReviewFeedbackRows,
    ReplanningEvidence.ManeuverReviewOperationalFeedback,
    ReplanningEvidence.ObservationQualityValues,
    ReplanningEvidence.OperatorReviewFeedbackRows,
    CampaignEvidence.ProviderResultValues,
    ReplanningEvidence.RealizedActivitySuccessValues,
    CampaignEvidence.RealizedFeedbackContext,
    ReplanningEvidence.RealizedFeedbackRows
  }

  def source(%{"source_feedback" => %{} = source} = row) when map_size(source) > 0 do
    {review_row(source, row), "source_feedback"}
  end

  def source(row), do: {review_row(row, row), "realized_feedback"}

  def review_row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> put_if_present("feedback_status", row["feedback_status"])
    |> put_if_present("status", row["realized_status"] || row["status"])
    |> put_operator_review_row_fallback(row, "activity_id", nil)
    |> put_operator_review_row_fallback(row, "id", "activity_id")
    |> put_operator_review_row_fallback(row, "timeline_id", "timeline_identity")
    |> put_operator_review_row_fallback(row, "scenario_id", nil)
    |> put_operator_review_row_fallback(row, "ground_station_id", nil)
    |> put_operator_review_row_fallback(row, "ground_station_id", "planned_ground_station_id")
    |> put_operator_review_row_fallback(row, "ground_station_id", "realized_ground_station_id")
    |> put_operator_review_row_fallback(row, "target_id", nil)
    |> put_operator_review_row_fallback(row, "target_id", "planned_target_id")
    |> put_operator_review_row_fallback(row, "target_id", "realized_target_id")
    |> put_operator_review_row_fallback(row, "contact_success", nil)
    |> put_operator_review_row_fallback(row, "contact_success_factor", nil)
    |> put_operator_review_row_fallback(row, "contact_result", nil)
    |> put_operator_review_row_fallback(row, "observation_success", nil)
    |> put_operator_review_row_fallback(row, "observation_success_factor", nil)
    |> put_operator_review_row_fallback(row, "observation_result", nil)
    |> put_operator_review_row_fallback(row, "command_success", nil)
    |> put_operator_review_row_fallback(row, "command_success_factor", nil)
    |> put_operator_review_row_fallback(row, "command_result", nil)
    |> put_operator_review_row_fallback(row, "maneuver_success", nil)
    |> put_operator_review_row_fallback(row, "maneuver_success_factor", nil)
    |> put_operator_review_row_fallback(row, "maneuver_result", nil)
    |> put_operator_review_row_fallback(row, "execution_uncertainty", nil)
    |> put_operator_review_row_fallback(row, "execution_uncertainty_status", nil)
    |> put_operator_review_row_fallback(row, "timing_3sigma_s", nil)
    |> put_operator_review_row_fallback(row, "delta_v_3sigma_km_s", nil)
    |> put_operator_review_row_fallback(row, "delta_v_3sigma_magnitude_km_s", nil)
    |> put_operator_review_row_fallback(row, "execution_uncertainty_source", nil)
    |> put_operator_review_row_fallback(row, "actual_throughput_mb", nil)
    |> put_operator_review_row_fallback(row, "estimated_throughput_mb", nil)
    |> put_operator_review_row_fallback(row, "required_downlink_mb", nil)
    |> put_operator_review_row_fallback(row, "completed_fraction", nil)
    |> put_feedback_weight_fields(row)
    |> put_if_present("type", OperatorReviewFeedbackRows.realized_feedback_type(row, source))
    |> put_if_present("_operator_review_feedback_status", row["feedback_status"])
    |> put_if_present("_operator_review_match_strategy", row["match_strategy"])
    |> put_if_present("_operator_review_realized_match_count", row["realized_match_count"])
    |> put_if_present(
      "_operator_review_invalid_realized_feedback_input",
      row["invalid_realized_feedback_input"]
    )
    |> put_if_present("_operator_review_invalid_activity_input", row["invalid_activity_input"])
  end

  def review_row?(row) do
    (row["source_review_type"] == "realized_feedback" or
       row["review_type"] == "realized_feedback" or
       row["import_action"] in ["review_realized_feedback", "record_realized_feedback"]) and
      pressure_events(row, "candidate") != []
  end

  def pressure_branch(row, source_path, index) do
    case pressure_events(row, source_path) do
      [] ->
        []

      events ->
        [
          %{
            "id" => pressure_branch_id(row, index),
            "label" => "Derived realized-feedback #{pressure_identity(row, index)}",
            "events" => events,
            "metadata" => %{"derived_source" => source_path}
          }
        ]
    end
  end

  def pressure_events(row, source_path) do
    cond do
      not RealizedFeedbackRows.operator_review_usable?(row) ->
        []

      RealizedFeedbackRows.operator_review_command?(row) ->
        [command_feedback_event(row, source_path)]

      RealizedFeedbackRows.operator_review_maneuver?(row) ->
        maneuver_feedback_events(row, source_path)

      RealizedFeedbackRows.operator_review_contact?(row) ->
        contact_feedback_events(row, source_path)

      RealizedFeedbackRows.operator_review_observation?(row) ->
        observation_feedback_events(row, source_path)

      true ->
        []
    end
    |> Enum.reject(&is_nil/1)
  end

  defp command_feedback_event(row, source_path) do
    case RealizedActivitySuccessValues.command(row) do
      value when is_number(value) and value < 1.0 ->
        row
        |> CommandWindowOperationalFeedback.pressure_event(source_path)
        |> Map.put("derivation_reasons", ["realized_command_feedback"])
        |> Map.put("feedback_scope", "realized_feedback")

      _value ->
        nil
    end
  end

  defp maneuver_feedback_event(row, source_path) do
    case ManeuverReviewFeedbackRows.success_value(row) do
      value when is_number(value) and value < 1.0 ->
        row
        |> ManeuverReviewOperationalFeedback.pressure_event(source_path)
        |> Map.put("derivation_reasons", ["realized_maneuver_feedback"])
        |> Map.put("feedback_scope", "realized_feedback")

      _value ->
        nil
    end
  end

  defp maneuver_feedback_events(row, source_path) do
    [
      maneuver_feedback_event(row, source_path),
      maneuver_uncertainty_feedback_event(row, source_path)
    ]
  end

  defp maneuver_uncertainty_feedback_event(row, source_path) do
    entry = ManeuverReviewExecutionUncertainty.entry(row)
    activity_id = RealizedFeedbackContext.activity_id(row)

    if entry == %{} or activity_id in [nil, ""] do
      nil
    else
      %{
        "type" => "maneuver_execution_uncertainty_feedback",
        "activity_id" => activity_id,
        "scenario_id" => row["scenario_id"],
        "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
        "ends_at_s" => ActivityTiming.activity_raw_end(row),
        "execution_uncertainty_status" => entry["execution_uncertainty_status"],
        "execution_uncertainty" => entry["execution_uncertainty"],
        "timing_3sigma_s" => entry["timing_3sigma_s"],
        "delta_v_3sigma_km_s" => entry["delta_v_3sigma_km_s"],
        "delta_v_3sigma_magnitude_km_s" => entry["delta_v_3sigma_magnitude_km_s"],
        "execution_uncertainty_source" => entry["execution_uncertainty_source"],
        "required_operator_action" => row["required_operator_action"],
        "scheduler_handoff_status" => row["scheduler_handoff_status"],
        "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
        "maneuver_id" => row["maneuver_id"],
        "derivation_reasons" => ["realized_maneuver_uncertainty"],
        "feedback_source" => source_path,
        "feedback_scope" => "realized_feedback",
        "feedback_key" => activity_id,
        "trust_boundary" => operator_review_trust_boundary(row)
      }
      |> Encoding.compact_map()
    end
  end

  defp contact_feedback_events(row, source_path) do
    [
      contact_success_feedback_event(row, source_path),
      station_throughput_feedback_event(row, source_path)
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp contact_success_feedback_event(row, source_path) do
    case RealizedActivitySuccessValues.contact(row) do
      value when is_number(value) and value < 1.0 ->
        contact_event(row, source_path, value)

      _value ->
        nil
    end
  end

  defp contact_event(row, source_path, value) do
    %{
      "type" => "contact_success_feedback",
      "ground_station_id" => Map.get(row, "ground_station_id") || Map.get(row, "station_id"),
      "activity_id" => RealizedFeedbackContext.activity_id(row),
      "scenario_id" => row["scenario_id"],
      "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
      "ends_at_s" => ActivityTiming.activity_raw_end(row),
      "contact_success_factor" => FeedbackNumericValues.clamp_unit_interval(value),
      "contact_result" => ProviderResultValues.artifact_value(row["contact_result"]),
      "required_operator_action" => row["required_operator_action"],
      "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
      "derivation_reasons" => ["realized_contact_feedback"],
      "feedback_source" => source_path,
      "feedback_scope" => "realized_feedback",
      "feedback_key" => Map.get(row, "ground_station_id") || Map.get(row, "station_id"),
      "trust_boundary" => operator_review_trust_boundary(row)
    }
    |> put_feedback_weight_fields(row)
    |> Encoding.compact_map()
  end

  def station_throughput_feedback_event(row, source_path) do
    case ContactThroughputFields.station_throughput_value(row) do
      value when is_number(value) and value < 1.0 ->
        station_throughput_event(row, source_path, value)

      _value ->
        nil
    end
  end

  defp station_throughput_event(row, source_path, value) do
    %{
      "type" => "station_throughput_feedback",
      "ground_station_id" => Map.get(row, "ground_station_id") || Map.get(row, "station_id"),
      "activity_id" => RealizedFeedbackContext.activity_id(row),
      "scenario_id" => row["scenario_id"],
      "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
      "ends_at_s" => ActivityTiming.activity_raw_end(row),
      "station_throughput_factor" => FeedbackNumericValues.clamp_unit_interval(value),
      "actual_throughput_mb" => row["actual_throughput_mb"],
      "estimated_throughput_mb" => row["estimated_throughput_mb"],
      "required_operator_action" => row["required_operator_action"],
      "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
      "derivation_reasons" => ["realized_station_throughput_feedback"],
      "feedback_source" => source_path,
      "feedback_scope" => "realized_feedback",
      "feedback_key" => Map.get(row, "ground_station_id") || Map.get(row, "station_id"),
      "trust_boundary" => operator_review_trust_boundary(row)
    }
    |> put_feedback_weight_fields(row)
    |> Encoding.compact_map()
  end

  defp observation_feedback_events(row, source_path) do
    case RealizedActivitySuccessValues.observation(row) do
      value when is_number(value) and value < 1.0 ->
        [observation_event(row, source_path, value)]

      _value ->
        []
    end
  end

  defp observation_event(row, source_path, value) do
    %{
      "type" => "observation_success_feedback",
      "target_id" => Map.get(row, "target_id") || Map.get(row, "id"),
      "activity_id" => RealizedFeedbackContext.activity_id(row),
      "scenario_id" => row["scenario_id"],
      "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
      "ends_at_s" => ActivityTiming.activity_raw_end(row),
      "observation_success_factor" => FeedbackNumericValues.clamp_unit_interval(value),
      "observation_result" => ProviderResultValues.artifact_value(row["observation_result"]),
      "required_operator_action" => row["required_operator_action"],
      "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
      "derivation_reasons" => ["realized_observation_feedback"],
      "feedback_source" => source_path,
      "feedback_scope" => "realized_feedback",
      "feedback_key" => Map.get(row, "target_id") || Map.get(row, "id"),
      "trust_boundary" => operator_review_trust_boundary(row)
    }
    |> put_feedback_weight_fields(row)
    |> put_observation_quality_feedback_fields(row)
    |> Encoding.compact_map()
  end

  defp pressure_branch_id(row, index),
    do: "derived_realized_feedback_#{pressure_identity(row, index)}"

  defp pressure_identity(row, index) do
    [
      RealizedFeedbackContext.activity_id(row),
      RealizedFeedbackContext.explicit_timeline_id(row),
      row["id"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end

  defp put_feedback_weight_fields(event, source) do
    [
      "feedback_weight",
      "feedback_weight_source",
      "feedback_sample_weight",
      "feedback_sample_weight_source",
      "sample_weight",
      "sample_weight_source",
      "confidence_weight",
      "confidence_weight_source"
    ]
    |> Enum.reduce(event, fn field, acc -> put_if_present(acc, field, source[field]) end)
  end

  defp put_observation_quality_feedback_fields(event, source) do
    event
    |> put_if_present("image_quality_score", ObservationQualityValues.image_quality_score(source))
    |> put_if_present(
      "image_quality_status",
      ObservationQualityValues.image_quality_status(source)
    )
    |> put_if_present(
      "image_quality_source",
      ObservationQualityValues.image_quality_source(source)
    )
    |> put_if_present(
      "cloud_cover_fraction",
      ObservationQualityValues.cloud_cover_fraction(source)
    )
    |> put_if_present("blur_score", ObservationQualityValues.blur_score(source))
  end

  defp operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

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
