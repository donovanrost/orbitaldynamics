defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffResourceMarginEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffResourceMarginFields

  def timeline_diff_changed_resource_margin_pressure_row?(row, policy) do
    row["diff_status"] == "changed" and
      timeline_diff_changed_resource_margin_events(row, "timeline_diff", policy) != []
  end

  def timeline_diff_changed_resource_margin_events(row, source_path, policy) do
    evidence = TimelineDiffResourceMarginFields.evidence(row)
    spacecraft_id = TimelineDiffResourceMarginFields.spacecraft_id(row, evidence)

    ["fuel_margin", "power_margin", "storage_margin", "downlink_margin", "thermal_margin_c"]
    |> Enum.flat_map(fn field ->
      value = ScalarValues.numeric_or_nil(evidence[field])

      threshold =
        TimelineDiffResourceMarginFields.threshold(evidence, policy, field)

      if is_number(value) and is_number(threshold) and value <= threshold do
        [
          timeline_diff_changed_resource_margin_event(
            row,
            source_path,
            evidence,
            spacecraft_id,
            field,
            value,
            threshold
          )
        ]
      else
        []
      end
    end)
  end

  defp timeline_diff_changed_resource_margin_event(
         row,
         source_path,
         evidence,
         spacecraft_id,
         field,
         value,
         threshold
       ) do
    %{
      "type" => "resource_margin_pressure",
      "scenario_id" => row["scenario_id"],
      "spacecraft_id" => spacecraft_id,
      "resource_field" => field,
      field => value * 1.0,
      "#{field}_threshold" => threshold,
      "temperature_c" => evidence["temperature_c"],
      "actual_temperature_c" => evidence["actual_temperature_c"],
      "measured_temperature_c" => evidence["measured_temperature_c"],
      "planned_temperature_c" => evidence["planned_temperature_c"],
      "min_operating_temperature_c" => evidence["min_operating_temperature_c"],
      "max_operating_temperature_c" => evidence["max_operating_temperature_c"],
      "thermal_status" => evidence["thermal_status"],
      "thermal_model" => evidence["thermal_model"],
      "thermal_source" => evidence["thermal_source"],
      "thermal_confidence" => evidence["thermal_confidence"],
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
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
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_resource_margin",
        "#{field}_timeline_diff_low"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => spacecraft_id,
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
