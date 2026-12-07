defmodule Orbital.ReplanningEvidence.TimelineDiffObservation.FeedbackEvents do
  @moduledoc false

  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.Events,
    as: TimelineDiffObservationEvents

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.Identity,
    as: TimelineDiffObservationIdentity

  def pressure_row?(row, policy) do
    row["diff_status"] == "changed" and observation?(row) and
      (TimelineDiffObservationEvents.timeline_diff_changed_observation_gap?(row) or
         TimelineDiffObservationIdentity.timeline_diff_changed_observation_target_identity_gap?(
           row
         ) or
         TimelineDiffObservationIdentity.timeline_diff_changed_observation_product_identity_gap?(
           row
         ) or
         TimelineDiffObservationEvents.timeline_diff_changed_observation_quality_gap?(row) or
         TimelineDiffObservationEvents.timeline_diff_changed_observation_pointing_gap?(row) or
         TimelineDiffObservationEvents.timeline_diff_changed_observation_lighting_gap?(row) or
         TimelineDiffObservationEvents.timeline_diff_changed_observation_target_priority_gap?(
           row,
           policy
         ))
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
      if(TimelineDiffObservationEvents.timeline_diff_changed_observation_gap?(row),
        do:
          TimelineDiffObservationEvents.timeline_diff_changed_observation_event(row, source_path)
      ),
      if(
        TimelineDiffObservationIdentity.timeline_diff_changed_observation_target_identity_gap?(
          row
        ),
        do:
          TimelineDiffObservationIdentity.timeline_diff_changed_observation_target_identity_event(
            row,
            source_path
          )
      ),
      if(
        TimelineDiffObservationIdentity.timeline_diff_changed_observation_product_identity_gap?(
          row
        ),
        do:
          TimelineDiffObservationIdentity.timeline_diff_changed_observation_product_identity_event(
            row,
            source_path
          )
      ),
      if(TimelineDiffObservationEvents.timeline_diff_changed_observation_quality_gap?(row),
        do: TimelineDiffObservationEvents.build(row, source_path)
      ),
      if(TimelineDiffObservationEvents.timeline_diff_changed_observation_pointing_gap?(row),
        do:
          TimelineDiffObservationEvents.timeline_diff_changed_observation_pointing_event(
            row,
            source_path
          )
      ),
      if(TimelineDiffObservationEvents.timeline_diff_changed_observation_lighting_gap?(row),
        do:
          TimelineDiffObservationEvents.timeline_diff_changed_observation_lighting_event(
            row,
            source_path
          )
      ),
      if(
        TimelineDiffObservationEvents.timeline_diff_changed_observation_target_priority_gap?(
          row,
          policy
        ),
        do:
          TimelineDiffObservationEvents.timeline_diff_changed_observation_target_priority_event(
            row,
            source_path
          )
      )
    ]
    |> Enum.reject(&is_nil/1)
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
end
