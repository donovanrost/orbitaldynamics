defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationIdentityFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationProductIdentityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationTargetIdentityFields

  def observation_target_match_status(row) do
    TimelineDiffObservationTargetIdentityFields.observation_target_match_status(row)
  end

  def explicit_observation_target_match_status(row) do
    TimelineDiffObservationTargetIdentityFields.explicit_observation_target_match_status(row)
  end

  def planned_observation_target_id(row) do
    TimelineDiffObservationTargetIdentityFields.planned_observation_target_id(row)
  end

  def realized_observation_target_id(row) do
    TimelineDiffObservationTargetIdentityFields.realized_observation_target_id(row)
  end

  def observation_product_identity_reasons(row) do
    TimelineDiffObservationProductIdentityFields.observation_product_identity_reasons(row)
  end

  def observation_product_identity_mismatch_fields(row) do
    TimelineDiffObservationProductIdentityFields.observation_product_identity_mismatch_fields(row)
  end

  def observation_product_identity_match_status(row, "product_ids") do
    TimelineDiffObservationProductIdentityFields.observation_product_identity_match_status(
      row,
      "product_ids"
    )
  end

  def observation_product_identity_match_status(row, field) do
    TimelineDiffObservationProductIdentityFields.observation_product_identity_match_status(
      row,
      field
    )
  end

  def observation_identity_id(row, "planned", field) do
    TimelineDiffObservationProductIdentityFields.observation_identity_id(
      row,
      "planned",
      field
    )
  end

  def observation_identity_id(row, "realized", field) do
    TimelineDiffObservationProductIdentityFields.observation_identity_id(
      row,
      "realized",
      field
    )
  end

  def observation_identity_ids(row, side, "product") do
    TimelineDiffObservationProductIdentityFields.observation_identity_ids(
      row,
      side,
      "product"
    )
  end
end
