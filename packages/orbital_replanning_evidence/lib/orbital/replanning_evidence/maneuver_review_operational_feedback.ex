defmodule Orbital.ReplanningEvidence.ManeuverReviewOperationalFeedback do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    CampaignEvidence.ActivityTiming,
    ReplanningEvidence.FeedbackNumericValues,
    ReplanningEvidence.ManeuverReviewExecutionUncertainty,
    ReplanningEvidence.ManeuverReviewFeedbackRows,
    CampaignEvidence.ProviderResultValues,
    ReplanningEvidence.RealizedFeedbackAggregation,
    CampaignEvidence.RealizedFeedbackContext,
    CampaignEvidence.ScalarValues
  }

  def from_rows(rows) do
    rates =
      rows
      |> Enum.filter(&ManeuverReviewFeedbackRows.feedback_row?/1)
      |> RealizedFeedbackAggregation.activity_average(&ManeuverReviewFeedbackRows.success_value/1)

    uncertainties = execution_uncertainty_feedback(rows)

    %{}
    |> put_feedback_map("maneuver_success_rate", rates)
    |> put_feedback_map("maneuver_execution_uncertainty", uncertainties)
  end

  def prior_plan_source_rows(report_rows, result_artifact_rows) do
    (report_rows ++ result_artifact_rows)
    |> source_rows()
  end

  def mission_state_source_rows(reports_with_sources) do
    reports_with_sources
    |> Enum.flat_map(fn {_source_path, report} -> Map.get(report, "rows", []) end)
    |> source_rows()
  end

  def source(%{"source_maneuver_review" => %{} = source} = row)
      when map_size(source) > 0 do
    {row(source, row), "source_maneuver_review"}
  end

  def source(row), do: {row(row, row), "maneuver_review"}

  def operator_review_rows(rows) do
    rows
    |> Enum.filter(&(&1["review_type"] == "maneuver_review"))
    |> Enum.map(fn row ->
      row(Map.get(row, "source_maneuver_review", row), row)
    end)
    |> Enum.map(&ManeuverReviewFeedbackRows.normalize/1)
  end

  def row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> put_default_if_present("activity_id", row["activity_id"] || row["maneuver_id"])
    |> put_default_if_present("maneuver_id", row["maneuver_id"])
    |> put_default_if_present("id", row["activity_id"] || row["maneuver_id"])
    |> put_default_if_present("type", row["maneuver_type"])
    |> put_default_if_present("scenario_id", row["scenario_id"])
    |> put_default_if_present("maneuver_success_factor", row["maneuver_success_factor"])
    |> put_default_if_present("maneuver_success", row["maneuver_success"])
    |> put_default_if_present("maneuver_result", row["maneuver_result"])
    |> put_default_if_present("execution_uncertainty", row["execution_uncertainty"])
    |> put_default_if_present(
      "execution_uncertainty_status",
      row["execution_uncertainty_status"]
    )
    |> put_default_if_present("timing_3sigma_s", row["timing_3sigma_s"])
    |> put_default_if_present("delta_v_3sigma_km_s", row["delta_v_3sigma_km_s"])
    |> put_default_if_present(
      "delta_v_3sigma_magnitude_km_s",
      row["delta_v_3sigma_magnitude_km_s"]
    )
    |> put_default_if_present(
      "execution_uncertainty_source",
      row["execution_uncertainty_source"]
    )
    |> put_default_if_present("required_operator_action", row["required_operator_action"])
    |> put_default_if_present("scheduler_handoff_status", row["scheduler_handoff_status"])
    |> put_feedback_weight_fields(row)
    |> ManeuverReviewFeedbackRows.normalize()
  end

  defp execution_uncertainty_feedback(rows) do
    ManeuverReviewExecutionUncertainty.feedback(
      rows,
      realized_feedback_activity_id: &RealizedFeedbackContext.activity_id/1,
      operational_feedback_key?: &ScalarValues.stable_id_string?/1
    )
  end

  defp put_default_if_present(map, _field, value) when value in [nil, "", [], %{}], do: map

  defp put_default_if_present(map, field, value) do
    case Map.get(map, field) do
      existing when existing in [nil, ""] -> Map.put(map, field, value)
      _existing -> map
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

  defp put_if_present(map, _key, value) when value in [nil, ""], do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  def review_row?(row) do
    (row["source_review_type"] == "maneuver_review" or row["review_type"] == "maneuver_review" or
       row["import_action"] == "review_maneuver") and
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
            "label" => "Derived maneuver-review feedback #{pressure_identity(row, index)}",
            "events" => events,
            "metadata" => %{"derived_source" => source_path}
          }
        ]
    end
  end

  def pressure_events(row, source_path) do
    [
      pressure_event(row, source_path),
      uncertainty_pressure_event(row, source_path)
    ]
    |> Enum.reject(&is_nil/1)
  end

  def pressure_event(row, source_path) do
    with value when is_number(value) <- ManeuverReviewFeedbackRows.success_value(row),
         true <- value < 1.0,
         activity_id when activity_id not in [nil, ""] <- RealizedFeedbackContext.activity_id(row) do
      %{
        "type" => "maneuver_success_feedback",
        "activity_id" => activity_id,
        "scenario_id" => row["scenario_id"],
        "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
        "ends_at_s" => ActivityTiming.activity_raw_end(row),
        "maneuver_success_factor" => FeedbackNumericValues.clamp_unit_interval(value),
        "maneuver_result" => ProviderResultValues.artifact_value(row["maneuver_result"]),
        "required_operator_action" => row["required_operator_action"],
        "scheduler_handoff_status" => row["scheduler_handoff_status"],
        "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
        "maneuver_id" => row["maneuver_id"],
        "derivation_reasons" => ["maneuver_review_feedback"],
        "feedback_source" => source_path,
        "feedback_scope" => "maneuver_review",
        "feedback_key" => activity_id,
        "trust_boundary" => operator_review_trust_boundary(row)
      }
      |> put_feedback_weight_fields(row)
      |> Encoding.compact_map()
    else
      _missing -> nil
    end
  end

  defp uncertainty_pressure_event(row, source_path) do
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
        "derivation_reasons" => ["maneuver_review_uncertainty"],
        "feedback_source" => source_path,
        "feedback_scope" => "maneuver_review",
        "feedback_key" => activity_id,
        "trust_boundary" => operator_review_trust_boundary(row)
      }
      |> Encoding.compact_map()
    end
  end

  defp source_rows(rows) do
    rows
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.map(&ManeuverReviewFeedbackRows.normalize/1)
  end

  defp put_feedback_map(feedback, _field, values) when values in [%{}, nil], do: feedback

  defp put_feedback_map(feedback, field, %{} = values), do: Map.put(feedback, field, values)

  defp operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp pressure_branch_id(row, index),
    do: "derived_maneuver_review_feedback_#{pressure_identity(row, index)}"

  defp pressure_identity(row, index) do
    [
      RealizedFeedbackContext.activity_id(row),
      row["maneuver_id"],
      RealizedFeedbackContext.explicit_timeline_id(row),
      row["id"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end
end
