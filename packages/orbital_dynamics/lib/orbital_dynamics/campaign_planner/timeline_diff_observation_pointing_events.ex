defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingFields

  def timeline_diff_changed_observation_pointing_gap?(row) do
    target_id = TimelineDiffObservationPointingFields.feedback_target_id(row)

    ScalarValues.stable_id_string?(target_id) and
      TimelineDiffObservationPointingFields.factor(row) < 1.0
  end

  def timeline_diff_changed_observation_pointing_event(row, source_path) do
    %{
      "type" => "observation_success_feedback",
      "target_id" => TimelineDiffObservationPointingFields.feedback_target_id(row),
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "observation_success_factor" => TimelineDiffObservationPointingFields.factor(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffStatusTransitionFields.status_transition(row),
      "transition_type" =>
        TimelineDiffStatusTransitionFields.transition_field(row, "transition_type"),
      "transition_category" =>
        TimelineDiffStatusTransitionFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffStatusTransitionFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffStatusTransitionFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => TimelineDiffObservationPointingFields.reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffObservationPointingFields.feedback_target_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> put_optional_string(
      "pointing_target_match_status",
      TimelineDiffObservationPointingFields.match_status(
        row,
        "pointing_target_match_status"
      )
    )
    |> put_optional_string(
      "pointing_mode_match_status",
      TimelineDiffObservationPointingFields.match_status(
        row,
        "pointing_mode_match_status"
      )
    )
    |> put_optional_string(
      "planned_pointing_target_id",
      TimelineDiffObservationPointingFields.planned_pointing_target_id(row)
    )
    |> put_optional_string(
      "realized_pointing_target_id",
      TimelineDiffObservationPointingFields.realized_pointing_target_id(row)
    )
    |> put_optional_string(
      "planned_pointing_mode",
      TimelineDiffObservationPointingFields.planned_pointing_mode(row)
    )
    |> put_optional_string(
      "realized_pointing_mode",
      TimelineDiffObservationPointingFields.realized_pointing_mode(row)
    )
    |> put_optional_string(
      "pointing_status",
      TimelineDiffObservationPointingFields.pointing_status(row)
    )
    |> put_optional_number(
      "pointing_error_deg",
      TimelineDiffObservationPointingFields.pointing_error_deg(row)
    )
    |> put_optional_string(
      "pointing_model",
      TimelineDiffObservationPointingFields.pointing_model(row)
    )
    |> put_optional_string(
      "pointing_source",
      TimelineDiffObservationPointingFields.pointing_source(row)
    )
    |> put_optional_string(
      "attitude_target_match_status",
      TimelineDiffObservationPointingFields.match_status(
        row,
        "attitude_target_match_status"
      )
    )
    |> put_optional_string(
      "attitude_mode_match_status",
      TimelineDiffObservationPointingFields.match_status(
        row,
        "attitude_mode_match_status"
      )
    )
    |> put_optional_string(
      "planned_attitude_target_id",
      TimelineDiffObservationPointingFields.planned_attitude_target_id(row)
    )
    |> put_optional_string(
      "realized_attitude_target_id",
      TimelineDiffObservationPointingFields.realized_attitude_target_id(row)
    )
    |> put_optional_string(
      "planned_attitude_mode",
      TimelineDiffObservationPointingFields.planned_attitude_mode(row)
    )
    |> put_optional_string(
      "realized_attitude_mode",
      TimelineDiffObservationPointingFields.realized_attitude_mode(row)
    )
    |> put_optional_string(
      "attitude_status",
      TimelineDiffObservationPointingFields.attitude_status(row)
    )
    |> put_optional_number(
      "attitude_error_deg",
      TimelineDiffObservationPointingFields.attitude_error_deg(row)
    )
    |> put_optional_string(
      "attitude_model",
      TimelineDiffObservationPointingFields.attitude_model(row)
    )
    |> put_optional_string(
      "attitude_source",
      TimelineDiffObservationPointingFields.attitude_source(row)
    )
  end

  defp put_optional_number(map, _field, value) when not is_number(value), do: map
  defp put_optional_number(map, field, value), do: Map.put(map, field, value)

  defp put_optional_string(map, _field, value) when value in [nil, ""], do: map
  defp put_optional_string(map, field, value), do: Map.put(map, field, value)
end
