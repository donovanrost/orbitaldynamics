defmodule Orbital.ReplanningEvidence.RealizedFeedbackPressureEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport,
    only: [
      put_if_present: 3,
      put_feedback_weight_fields: 2
    ]

  alias Orbital.Lineage.Branch
  alias Orbital.ReplanningEvidence.PressureSupport

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    ReplanningEvidence.CommandWindowOperationalFeedback,
    ReplanningEvidence.ContactThroughputFields,
    ReplanningEvidence.ManeuverReviewFeedbackRows,
    ReplanningEvidence.ManeuverReviewOperationalFeedback,
    ReplanningEvidence.OperatorReviewFeedbackRows,
    ReplanningEvidence.RealizedActivitySuccessValues,
    CampaignEvidence.RealizedFeedbackContext,
    ReplanningEvidence.RealizedFeedbackRows,
    ReplanningEvidence.ReviewFeedbackEvents
  }

  # Row fields a realized-feedback review row fills from the row when its source report lacks them.
  @row_fallbacks ~w(activity_id scenario_id ground_station_id target_id contact_success contact_success_factor contact_result observation_success observation_success_factor observation_result command_success command_success_factor command_result maneuver_success maneuver_success_factor maneuver_result execution_uncertainty execution_uncertainty_status timing_3sigma_s delta_v_3sigma_km_s delta_v_3sigma_magnitude_km_s execution_uncertainty_source actual_throughput_mb estimated_throughput_mb required_downlink_mb completed_fraction) ++
                   [
                     {"id", "activity_id"},
                     {"timeline_id", "timeline_identity"},
                     {"ground_station_id", "planned_ground_station_id"},
                     {"ground_station_id", "realized_ground_station_id"},
                     {"target_id", "planned_target_id"},
                     {"target_id", "realized_target_id"}
                   ]

  def source(%{"source_feedback" => %{} = source} = row) when map_size(source) > 0 do
    {review_row(source, row), "source_feedback"}
  end

  def source(row), do: {review_row(row, row), "realized_feedback"}

  def review_row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> put_if_present("feedback_status", row["feedback_status"])
    |> put_if_present("status", row["realized_status"] || row["status"])
    |> PressureSupport.put_row_fallbacks(row, @row_fallbacks)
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
    ReviewFeedbackEvents.maneuver_uncertainty_event(row, source_path, %{
      scope: "realized_feedback",
      reasons: ["realized_maneuver_uncertainty"]
    })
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
        success_event(:contact, row, source_path, value, "realized_contact_feedback")

      _value ->
        nil
    end
  end

  def station_throughput_feedback_event(row, source_path) do
    case ContactThroughputFields.station_throughput_value(row) do
      value when is_number(value) and value < 1.0 ->
        success_event(
          :station_throughput,
          row,
          source_path,
          value,
          "realized_station_throughput_feedback"
        )

      _value ->
        nil
    end
  end

  defp observation_feedback_events(row, source_path) do
    case RealizedActivitySuccessValues.observation(row) do
      value when is_number(value) and value < 1.0 ->
        [
          success_event(
            :observation,
            row,
            source_path,
            value,
            "realized_observation_feedback",
            true
          )
        ]

      _value ->
        []
    end
  end

  defp success_event(kind, row, source_path, value, reason, quality \\ false) do
    ReviewFeedbackEvents.success_event(kind, row, source_path, value, %{
      scope: "realized_feedback",
      reasons: [reason],
      quality: quality
    })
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
end
