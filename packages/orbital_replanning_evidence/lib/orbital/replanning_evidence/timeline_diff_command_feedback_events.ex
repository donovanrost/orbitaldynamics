defmodule Orbital.ReplanningEvidence.TimelineDiffCommandFeedbackEvents do
  @moduledoc false

  alias Orbital.{
    ReplanningEvidence.FeedbackNumericValues,
    CampaignEvidence.ProviderResultValues,
    ReplanningEvidence.RealizedActivitySuccessValues,
    CampaignEvidence.ScalarValues,
    ReplanningEvidence.TimelineDiffFields
  }

  def pressure_row?(row) do
    row["diff_status"] == "changed" and command?(row) and gap?(row)
  end

  def command?(row) do
    type =
      row["replacement_activity_type"] || row["source_activity_type"] ||
        get_in(row, ["replacement_activity_context", "activity_type"]) ||
        get_in(row, ["replacement_activity_context", "type"]) ||
        get_in(row, ["source_activity_context", "activity_type"]) ||
        get_in(row, ["source_activity_context", "type"])

    direction =
      row["replacement_direction"] || row["source_direction"] ||
        get_in(row, ["replacement_activity_context", "direction"]) ||
        get_in(row, ["source_activity_context", "direction"])

    type in ["command", "health_check"] or
      (type in ["planned_contact", "contact"] and
         direction in ["command", "uplink", "health_check"])
  end

  def gap?(row) do
    case success_factor(row) do
      value when is_number(value) -> value < 1.0
      _value -> false
    end
  end

  def event(row, source_path) do
    %{
      "type" => "command_success_feedback",
      "activity_id" => row["source_activity_id"] || row["replacement_activity_id"],
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "command_success_factor" => success_factor(row),
      "command_result" => command_result(row),
      "realized_status" => TimelineDiffFields.realized_status(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_command"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => row["source_activity_id"] || row["replacement_activity_id"],
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
  end

  def success_factor(row) do
    [
      row["command_success_factor"],
      row["replacement_command_success_factor"],
      get_in(row, ["replacement_activity_context", "command_success_factor"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        FeedbackNumericValues.clamp_unit_interval(value)

      _value ->
        row
        |> TimelineDiffFields.replacement_evidence()
        |> RealizedActivitySuccessValues.command()
    end
  end

  def command_result(row) do
    [
      row["replacement_command_result"],
      get_in(row, ["replacement_activity_context", "command_result"]),
      row["command_result"],
      row["source_command_result"],
      get_in(row, ["source_activity_context", "command_result"])
    ]
    |> Enum.map(&ProviderResultValues.artifact_value(&1))
    |> Enum.find(&ProviderResultValues.artifact_string?(&1))
  end
end
