defmodule Orbital.ReplanningEvidence.OperationalTimelinePressureEvents do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    CampaignEvidence.ActivityTiming,
    ReplanningEvidence.CommandWindowOperationalFeedback,
    ReplanningEvidence.FeedbackNumericValues,
    ReplanningEvidence.ManeuverReviewExecutionUncertainty,
    ReplanningEvidence.ManeuverReviewOperationalFeedback,
    ReplanningEvidence.ObservationQualityValues,
    ReplanningEvidence.OperatorReviewFeedbackRows,
    CampaignEvidence.ProviderResultValues,
    CampaignEvidence.RowFields,
    ReplanningEvidence.RealizedActivitySuccessValues,
    CampaignEvidence.RealizedFeedbackContext,
    ReplanningEvidence.RealizedFeedbackPressureEvents,
    ReplanningEvidence.RealizedFeedbackRows
  }

  def review_row?(row) do
    (row["source_review_type"] == "operational_timeline_review" or
       row["review_type"] == "operational_timeline_review" or
       row["import_action"] == "review_operational_timeline") and
      pressure_events(OperatorReviewFeedbackRows.operational_timeline_row(row), "candidate") != []
  end

  def pressure_branch(row, source_path, index) do
    case pressure_events(row, source_path) do
      [] ->
        []

      events ->
        [
          %{
            "id" => pressure_branch_id(row, index),
            "label" => "Derived operational-timeline feedback #{pressure_identity(row, index)}",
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
        row
        |> command_feedback_event(source_path)
        |> feedback_event("operational_timeline_command_feedback")

      RealizedFeedbackRows.operator_review_maneuver?(row) ->
        row
        |> maneuver_feedback_events(source_path)

      RealizedFeedbackRows.operator_review_contact?(row) ->
        [
          row
          |> contact_success_feedback_event(source_path)
          |> feedback_event("operational_timeline_contact_feedback"),
          row
          |> station_throughput_feedback_event(source_path)
          |> feedback_event("operational_timeline_contact_throughput")
        ]

      RealizedFeedbackRows.operator_review_observation?(row) ->
        row
        |> observation_feedback_event(source_path)
        |> feedback_event("operational_timeline_observation_feedback")

      true ->
        []
    end
    |> List.wrap()
    |> Kernel.++([
      row
      |> integrity_feedback_event(source_path)
      |> feedback_event("operational_timeline_integrity_feedback")
    ])
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&Map.merge(&1, activity_integrity_context(row)))
  end

  defp command_feedback_event(row, source_path) do
    CommandWindowOperationalFeedback.pressure_event(row, source_path)
  end

  defp maneuver_feedback_events(row, source_path) do
    [
      row
      |> maneuver_feedback_event(source_path)
      |> feedback_event("operational_timeline_maneuver_feedback"),
      row
      |> maneuver_uncertainty_feedback_event(source_path)
      |> feedback_event("operational_timeline_maneuver_uncertainty")
    ]
  end

  defp maneuver_feedback_event(row, source_path) do
    ManeuverReviewOperationalFeedback.pressure_event(row, source_path)
  end

  defp station_throughput_feedback_event(row, source_path) do
    RealizedFeedbackPressureEvents.station_throughput_feedback_event(row, source_path)
  end

  defp feedback_event(nil, _reason), do: nil

  defp feedback_event(event, reason) do
    event
    |> Map.put("derivation_reasons", [reason])
    |> Map.put("feedback_scope", "operational_timeline")
  end

  defp integrity_feedback_event(row, source_path) do
    issue_context = integrity_issue_context(row)
    activity_id = realized_feedback_activity_id(row)
    timeline_id = explicit_timeline_id(row)

    if issue_context == %{} or (activity_id in [nil, ""] and timeline_id in [nil, ""]) do
      nil
    else
      %{
        "type" => "timeline_integrity_feedback",
        "activity_id" => activity_id,
        "timeline_id" => timeline_id,
        "scenario_id" => row["scenario_id"],
        "required_operator_action" =>
          row["required_operator_action"] || "review_timeline_integrity",
        "feedback_source" => source_path,
        "feedback_key" => activity_id || timeline_id,
        "trust_boundary" => operator_review_trust_boundary(row)
      }
      |> Map.merge(activity_integrity_context(row))
      |> Encoding.compact_map()
    end
  end

  def activity_integrity_context(row) do
    %{
      "dependency_activity_ids" => row["dependency_activity_ids"],
      "dependency_timeline_ids" => row["dependency_timeline_ids"],
      "exclusive_with_activity_ids" => row["exclusive_with_activity_ids"],
      "exclusive_with_timeline_ids" => row["exclusive_with_timeline_ids"],
      "exclusivity_group" => row["exclusivity_group"]
    }
    |> Map.merge(integrity_issue_context(row))
    |> reject_empty_values()
  end

  def integrity_issue_context(row) do
    %{
      "missing_dependency_activity_ids" => row["missing_dependency_activity_ids"],
      "missing_dependency_timeline_ids" => row["missing_dependency_timeline_ids"],
      "dependency_cycle_activity_ids" => row["dependency_cycle_activity_ids"],
      "dependency_cycle_timeline_ids" => row["dependency_cycle_timeline_ids"],
      "dependency_order_violation_activity_ids" => row["dependency_order_violation_activity_ids"],
      "dependency_order_violation_timeline_ids" => row["dependency_order_violation_timeline_ids"],
      "exclusivity_violation_activity_ids" => row["exclusivity_violation_activity_ids"],
      "exclusivity_violation_timeline_ids" => row["exclusivity_violation_timeline_ids"],
      "exclusivity_violation_group" => row["exclusivity_violation_group"]
    }
    |> reject_empty_values()
  end

  defp contact_success_feedback_event(row, source_path) do
    case operational_timeline_contact_success_value(row) do
      value when is_number(value) and value < 1.0 ->
        %{
          "type" => "contact_success_feedback",
          "ground_station_id" => Map.get(row, "ground_station_id") || Map.get(row, "station_id"),
          "activity_id" => realized_feedback_activity_id(row),
          "scenario_id" => row["scenario_id"],
          "starts_at_s" => activity_raw_start(row) || 0.0,
          "ends_at_s" => activity_raw_end(row),
          "contact_success_factor" => FeedbackNumericValues.clamp_unit_interval(value),
          "contact_result" => ProviderResultValues.artifact_value(row["contact_result"]),
          "required_operator_action" => row["required_operator_action"],
          "timeline_id" => explicit_timeline_id(row),
          "feedback_source" => source_path,
          "feedback_scope" => "operational_timeline",
          "feedback_key" => Map.get(row, "ground_station_id") || Map.get(row, "station_id"),
          "trust_boundary" => operator_review_trust_boundary(row)
        }
        |> put_feedback_weight_fields(row)
        |> put_observation_quality_feedback_fields(row)
        |> Encoding.compact_map()

      _value ->
        nil
    end
  end

  defp maneuver_uncertainty_feedback_event(row, source_path) do
    entry = ManeuverReviewExecutionUncertainty.entry(row)
    activity_id = realized_feedback_activity_id(row)

    if entry == %{} or activity_id in [nil, ""] do
      nil
    else
      %{
        "type" => "maneuver_execution_uncertainty_feedback",
        "activity_id" => activity_id,
        "scenario_id" => row["scenario_id"],
        "starts_at_s" => activity_raw_start(row) || 0.0,
        "ends_at_s" => activity_raw_end(row),
        "execution_uncertainty_status" => entry["execution_uncertainty_status"],
        "execution_uncertainty" => entry["execution_uncertainty"],
        "timing_3sigma_s" => entry["timing_3sigma_s"],
        "delta_v_3sigma_km_s" => entry["delta_v_3sigma_km_s"],
        "delta_v_3sigma_magnitude_km_s" => entry["delta_v_3sigma_magnitude_km_s"],
        "execution_uncertainty_source" => entry["execution_uncertainty_source"],
        "required_operator_action" => row["required_operator_action"],
        "scheduler_handoff_status" => row["scheduler_handoff_status"],
        "timeline_id" => explicit_timeline_id(row),
        "maneuver_id" => row["maneuver_id"],
        "feedback_source" => source_path,
        "feedback_scope" => "operational_timeline",
        "feedback_key" => activity_id,
        "trust_boundary" => operator_review_trust_boundary(row)
      }
      |> Encoding.compact_map()
    end
  end

  defp observation_feedback_event(row, source_path) do
    case operational_timeline_observation_success_value(row) do
      value when is_number(value) and value < 1.0 ->
        %{
          "type" => "observation_success_feedback",
          "target_id" => Map.get(row, "target_id") || Map.get(row, "id"),
          "activity_id" => realized_feedback_activity_id(row),
          "scenario_id" => row["scenario_id"],
          "starts_at_s" => activity_raw_start(row) || 0.0,
          "ends_at_s" => activity_raw_end(row),
          "observation_success_factor" => FeedbackNumericValues.clamp_unit_interval(value),
          "observation_result" => ProviderResultValues.artifact_value(row["observation_result"]),
          "required_operator_action" => row["required_operator_action"],
          "timeline_id" => explicit_timeline_id(row),
          "feedback_source" => source_path,
          "feedback_scope" => "operational_timeline",
          "feedback_key" => Map.get(row, "target_id") || Map.get(row, "id"),
          "trust_boundary" => operator_review_trust_boundary(row)
        }
        |> put_feedback_weight_fields(row)
        |> put_observation_quality_feedback_fields(row)
        |> Encoding.compact_map()

      _value ->
        nil
    end
  end

  defp pressure_branch_id(row, index),
    do: "derived_operational_timeline_feedback_#{pressure_identity(row, index)}"

  defp pressure_identity(row, index) do
    [
      realized_feedback_activity_id(row),
      explicit_timeline_id(row),
      row["id"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end

  defp activity_raw_start(row) do
    ActivityTiming.activity_raw_start(row)
  end

  defp activity_raw_end(row) do
    ActivityTiming.activity_raw_end(row)
  end

  defp explicit_timeline_id(row) do
    RealizedFeedbackContext.explicit_timeline_id(row)
  end

  defp realized_feedback_activity_id(row) do
    RealizedFeedbackContext.activity_id(row)
  end

  defp reject_empty_values(row) do
    RowFields.reject_empty_values(row)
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

  defp put_if_present(map, _key, value) when value in [nil, ""], do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  defp operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end
end
