defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationProductIdentityFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationProductIdentityLookupFields

  def observation_product_identity_reasons(row) do
    [
      "timeline_diff_changed_activity",
      "timeline_diff_changed_observation_product_identity"
    ] ++
      Enum.map(
        observation_product_identity_mismatch_fields(row),
        &"#{&1}_mismatch"
      )
  end

  def observation_product_identity_mismatch_fields(row) do
    ["collection", "product", "product_ids", "payload", "instrument"]
    |> Enum.filter(&(explicit_observation_product_identity_match_status(row, &1) == "mismatch"))
  end

  def observation_product_identity_match_status(row, "product_ids") do
    explicit_observation_product_identity_match_status(row, "product_ids") ||
      TimelineDiffFieldValues.match_status(
        observation_identity_ids(row, "planned", "product"),
        observation_identity_ids(row, "realized", "product")
      )
  end

  def observation_product_identity_match_status(row, field) do
    explicit_observation_product_identity_match_status(row, field) ||
      TimelineDiffFieldValues.match_status(
        observation_identity_id(row, "planned", field),
        observation_identity_id(row, "realized", field)
      )
  end

  def observation_identity_id(row, "planned", field) do
    TimelineDiffObservationProductIdentityLookupFields.observation_identity_id(
      row,
      "planned",
      field
    )
  end

  def observation_identity_id(row, "realized", field) do
    TimelineDiffObservationProductIdentityLookupFields.observation_identity_id(
      row,
      "realized",
      field
    )
  end

  def observation_identity_ids(row, side, "product") do
    TimelineDiffObservationProductIdentityLookupFields.observation_identity_ids(
      row,
      side,
      "product"
    )
  end

  defp explicit_observation_product_identity_match_status(row, field) do
    status_field = "#{field}_match_status"

    TimelineDiffFieldValues.first_string(row, [
      status_field,
      "replacement_#{status_field}",
      ["replacement_activity_context", status_field],
      "source_#{status_field}",
      ["source_activity_context", status_field]
    ])
    |> ScalarValues.normalized_status_token()
  end
end
