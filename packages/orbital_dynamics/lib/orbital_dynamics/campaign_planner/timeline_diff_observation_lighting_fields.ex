defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingAssessment
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingConditionFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingEclipseFields

  def observation_lighting_factor(row) do
    TimelineDiffObservationLightingAssessment.observation_lighting_factor(row)
  end

  def observation_lighting_evidence?(row) do
    TimelineDiffObservationLightingAssessment.observation_lighting_evidence?(row)
  end

  def observation_lighting_reasons(row) do
    TimelineDiffObservationLightingAssessment.observation_lighting_reasons(row)
  end

  def lighting_condition_match_status(row) do
    TimelineDiffObservationLightingConditionFields.lighting_condition_match_status(row)
  end

  def planned_lighting_condition(row) do
    TimelineDiffObservationLightingConditionFields.planned_lighting_condition(row)
  end

  def realized_lighting_condition(row) do
    TimelineDiffObservationLightingConditionFields.realized_lighting_condition(row)
  end

  def lighting_condition_detail(row) do
    TimelineDiffObservationLightingConditionFields.lighting_condition_detail(row)
  end

  def lighting_condition_model(row) do
    TimelineDiffObservationLightingConditionFields.lighting_condition_model(row)
  end

  def lighting_detail_model(row) do
    TimelineDiffObservationLightingConditionFields.lighting_detail_model(row)
  end

  def lighting_confidence(row) do
    TimelineDiffObservationLightingConditionFields.lighting_confidence(row)
  end

  def eclipse_overlap_fraction(row) do
    TimelineDiffObservationLightingEclipseFields.eclipse_overlap_fraction(row)
  end

  def eclipse_overlap_s(row) do
    TimelineDiffObservationLightingEclipseFields.eclipse_overlap_s(row)
  end
end
