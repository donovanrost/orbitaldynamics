defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffManeuverFeedbackEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues
  alias OrbitalDynamics.CampaignPlanner.ManeuverReviewExecutionUncertainty
  alias OrbitalDynamics.CampaignPlanner.ProviderResultValues
  alias OrbitalDynamics.CampaignPlanner.RealizedActivitySuccessValues
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.{
    FeedbackNumericValues,
    ManeuverReviewExecutionUncertainty,
    ProviderResultValues,
    RealizedActivitySuccessValues,
    ScalarValues,
    TimelineDiffActivityFields,
    TimelineDiffStatusTransitionFields,
    ValueEncoding
  }

  def pressure_row?(row) do
    row["diff_status"] == "changed" and maneuver?(row) and
      (gap?(row) or uncertainty_gap?(row))
  end

  def maneuver?(row) do
    type =
      row["replacement_activity_type"] || row["source_activity_type"] ||
        get_in(row, ["replacement_activity_context", "activity_type"]) ||
        get_in(row, ["replacement_activity_context", "type"]) ||
        get_in(row, ["source_activity_context", "activity_type"]) ||
        get_in(row, ["source_activity_context", "type"])

    operational_kind =
      row["replacement_operational_kind"] || row["source_operational_kind"] ||
        get_in(row, ["replacement_activity_context", "operational_kind"]) ||
        get_in(row, ["source_activity_context", "operational_kind"])

    type in ["maneuver", "impulsive_burn"] or operational_kind == "maneuver"
  end

  def gap?(row) do
    case success_factor(row) do
      value when is_number(value) -> value < 1.0
      _value -> false
    end
  end

  def uncertainty_gap?(row) do
    execution_uncertainty_entry(row) != %{}
  end

  def events(row, source_path) do
    [
      if(gap?(row),
        do: event(row, source_path)
      ),
      if(uncertainty_gap?(row),
        do: uncertainty_event(row, source_path)
      )
    ]
    |> Enum.reject(&is_nil/1)
  end

  def event(row, source_path) do
    %{
      "type" => "maneuver_success_feedback",
      "activity_id" => row["source_activity_id"] || row["replacement_activity_id"],
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "maneuver_success_factor" => success_factor(row),
      "maneuver_result" => result(row),
      "realized_status" => TimelineDiffStatusTransitionFields.realized_status(row),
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
        "timeline_diff_changed_maneuver"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => row["source_activity_id"] || row["replacement_activity_id"],
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  def uncertainty_event(row, source_path) do
    entry = execution_uncertainty_entry(row)

    if entry == %{} do
      nil
    else
      %{
        "type" => "maneuver_execution_uncertainty_feedback",
        "activity_id" => row["source_activity_id"] || row["replacement_activity_id"],
        "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
        "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
        "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
        "execution_uncertainty_status" => entry["execution_uncertainty_status"],
        "execution_uncertainty" => entry["execution_uncertainty"],
        "timing_3sigma_s" => entry["timing_3sigma_s"],
        "delta_v_3sigma_km_s" => entry["delta_v_3sigma_km_s"],
        "delta_v_3sigma_magnitude_km_s" => entry["delta_v_3sigma_magnitude_km_s"],
        "execution_uncertainty_source" => entry["execution_uncertainty_source"],
        "source_activity_id" => row["source_activity_id"],
        "replacement_activity_id" => row["replacement_activity_id"],
        "source_activity_ids" => TimelineDiffActivityFields.changed_source_activity_ids(row),
        "timeline_id" => row["timeline_id"],
        "maneuver_id" =>
          row["maneuver_id"] ||
            get_in(row, ["replacement_activity_context", "maneuver_id"]) ||
            get_in(row, ["source_activity_context", "maneuver_id"]),
        "diff_status" => row["diff_status"],
        "changed_fields" => row["changed_fields"],
        "required_operator_action" => row["required_operator_action"],
        "status_transition" => TimelineDiffStatusTransitionFields.status_transition(row),
        "transition_type" =>
          TimelineDiffStatusTransitionFields.transition_field(row, "transition_type"),
        "transition_category" =>
          TimelineDiffStatusTransitionFields.transition_field(
            row,
            "transition_category"
          ),
        "transition_reason" => TimelineDiffStatusTransitionFields.transition_reason(row),
        "requires_operator_review" =>
          TimelineDiffStatusTransitionFields.transition_field(
            row,
            "requires_operator_review"
          ),
        "derivation_reasons" => [
          "timeline_diff_changed_activity",
          "timeline_diff_changed_maneuver_uncertainty"
        ],
        "feedback_source" => source_path,
        "feedback_scope" => "timeline_diff",
        "feedback_key" => row["source_activity_id"] || row["replacement_activity_id"],
        "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
      }
      |> Encoding.compact_map()
    end
  end

  def success_factor(row) do
    [
      row["maneuver_success_factor"],
      row["replacement_maneuver_success_factor"],
      get_in(row, ["replacement_activity_context", "maneuver_success_factor"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        FeedbackNumericValues.clamp_unit_interval(value)

      _value ->
        row
        |> TimelineDiffActivityFields.replacement_evidence()
        |> RealizedActivitySuccessValues.maneuver()
    end
  end

  def result(row) do
    [
      row["replacement_maneuver_result"],
      get_in(row, ["replacement_activity_context", "maneuver_result"]),
      row["maneuver_result"],
      row["source_maneuver_result"],
      get_in(row, ["source_activity_context", "maneuver_result"])
    ]
    |> Enum.map(&ProviderResultValues.artifact_value(&1))
    |> Enum.find(&ProviderResultValues.artifact_string?(&1))
  end

  def execution_uncertainty_entry(row) do
    [
      uncertainty_evidence(row, "replacement"),
      uncertainty_evidence(row, nil),
      uncertainty_evidence(row, "source")
    ]
    |> Enum.map(&ManeuverReviewExecutionUncertainty.entry(&1))
    |> Enum.find(&(&1 != %{}))
    |> case do
      nil -> %{}
      entry -> entry
    end
  end

  defp uncertainty_evidence(row, nil), do: row

  defp uncertainty_evidence(row, side) do
    context =
      Encoding.stringify_keys(row["#{side}_activity_context"] || %{})

    row
    |> Map.merge(context)
    |> put_default_if_present(
      "execution_uncertainty",
      row["#{side}_execution_uncertainty"]
    )
    |> put_default_if_present(
      "execution_uncertainty_status",
      row["#{side}_execution_uncertainty_status"]
    )
    |> put_default_if_present(
      "timing_3sigma_s",
      row["#{side}_timing_3sigma_s"]
    )
    |> put_default_if_present(
      "delta_v_3sigma_km_s",
      row["#{side}_delta_v_3sigma_km_s"]
    )
    |> put_default_if_present(
      "delta_v_3sigma_magnitude_km_s",
      row["#{side}_delta_v_3sigma_magnitude_km_s"]
    )
    |> put_default_if_present(
      "execution_uncertainty_source",
      row["#{side}_execution_uncertainty_source"]
    )
  end

  defp put_default_if_present(map, _field, value) when value in [nil, "", [], %{}], do: map

  defp put_default_if_present(map, field, value) do
    Map.put_new(map, field, value)
  end
end
