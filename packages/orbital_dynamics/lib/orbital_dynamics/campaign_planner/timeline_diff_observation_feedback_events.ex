defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers

  alias OrbitalDynamics.CampaignPlanner.{
    FeedbackNumericValues,
    ObservationFeedbackEvents,
    ProviderResultValues,
    RealizedActivitySuccessValues,
    ScalarValues,
    ScoreTermIdentifiers,
    TargetPriorityFeedbackEvents,
    TimelineDiffActivityFields,
    TimelineDiffFieldValues,
    TimelineDiffObservationIdentityEvents,
    TimelineDiffObservationLightingEvents,
    TimelineDiffObservationOutcomeEvents,
    TimelineDiffObservationPointingEvents,
    TimelineDiffObservationPriorityEvents,
    TimelineDiffObservationQualityEvents,
    TimelineDiffStatusTransitionFields,
    ValueEncoding
  }

  def pressure_row?(row, policy) do
    row["diff_status"] == "changed" and observation?(row) and
      (observation_gap?(row) or
         target_identity_gap?(row) or
         product_identity_gap?(row) or
         quality_gap?(row) or
         pointing_gap?(row) or
         lighting_gap?(row) or
         target_priority_gap?(row, policy))
  end

  def observation?(row) do
    type =
      row["replacement_activity_type"] || row["source_activity_type"] ||
        get_in(row, ["replacement_activity_context", "activity_type"]) ||
        get_in(row, ["replacement_activity_context", "type"]) ||
        get_in(row, ["source_activity_context", "activity_type"]) ||
        get_in(row, ["source_activity_context", "type"])

    type in ["observe", "observation", "target_visibility", "imaging"]
  end

  def events(row, source_path, policy) do
    [
      if(observation_gap?(row),
        do: observation_event(row, source_path)
      ),
      if(target_identity_gap?(row),
        do: target_identity_event(row, source_path)
      ),
      if(product_identity_gap?(row),
        do: product_identity_event(row, source_path)
      ),
      if(quality_gap?(row),
        do: quality_event(row, source_path)
      ),
      if(pointing_gap?(row),
        do: pointing_event(row, source_path)
      ),
      if(lighting_gap?(row),
        do: lighting_event(row, source_path)
      ),
      if(target_priority_gap?(row, policy),
        do: target_priority_event(row, source_path)
      )
    ]
    |> Enum.reject(&is_nil/1)
  end

  def observation_gap?(row) do
    TimelineDiffObservationOutcomeEvents.timeline_diff_changed_observation_gap?(row)
  end

  def quality_gap?(row) do
    TimelineDiffObservationQualityEvents.timeline_diff_changed_observation_quality_gap?(row)
  end

  def observation_event(row, source_path) do
    TimelineDiffObservationOutcomeEvents.timeline_diff_changed_observation_event(
      row,
      source_path
    )
  end

  def target_identity_gap?(row) do
    TimelineDiffObservationIdentityEvents.timeline_diff_changed_observation_target_identity_gap?(
      row
    )
  end

  def target_identity_event(row, source_path) do
    TimelineDiffObservationIdentityEvents.timeline_diff_changed_observation_target_identity_event(
      row,
      source_path
    )
  end

  def product_identity_gap?(row) do
    TimelineDiffObservationIdentityEvents.timeline_diff_changed_observation_product_identity_gap?(
      row
    )
  end

  def product_identity_event(row, source_path) do
    TimelineDiffObservationIdentityEvents.timeline_diff_changed_observation_product_identity_event(
      row,
      source_path
    )
  end

  def quality_event(row, source_path) do
    TimelineDiffObservationQualityEvents.timeline_diff_changed_observation_quality_event(
      row,
      source_path
    )
  end

  def pointing_gap?(row) do
    TimelineDiffObservationPointingEvents.timeline_diff_changed_observation_pointing_gap?(row)
  end

  def pointing_event(row, source_path) do
    TimelineDiffObservationPointingEvents.timeline_diff_changed_observation_pointing_event(
      row,
      source_path
    )
  end

  def lighting_gap?(row) do
    TimelineDiffObservationLightingEvents.timeline_diff_changed_observation_lighting_gap?(row)
  end

  def lighting_event(row, source_path) do
    TimelineDiffObservationLightingEvents.timeline_diff_changed_observation_lighting_event(
      row,
      source_path
    )
  end

  def target_priority_gap?(row, policy) do
    TimelineDiffObservationPriorityEvents.timeline_diff_changed_observation_target_priority_gap?(
      row,
      policy
    )
  end

  def target_priority_event(row, source_path) do
    TimelineDiffObservationPriorityEvents.timeline_diff_changed_observation_target_priority_event(
      row,
      source_path
    )
  end

  def target_id(row) do
    replacement_context = Map.get(row, "replacement_activity_context", %{})
    source_context = Map.get(row, "source_activity_context", %{})

    [
      row["replacement_target_id"],
      row["source_target_id"],
      ScoreTermIdentifiers.entity_id(row["replacement_target"], ["target_id", "id"]),
      ScoreTermIdentifiers.entity_id(row["source_target"], ["target_id", "id"]),
      get_in(row, ["replacement_activity_context", "target_id"]),
      get_in(row, ["source_activity_context", "target_id"]),
      ScoreTermIdentifiers.entity_id(replacement_context["target"], [
        "target_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(source_context["target"], ["target_id", "id"])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  def result(row) do
    TimelineDiffObservationOutcomeEvents.timeline_diff_changed_observation_result(row)
  end
end
