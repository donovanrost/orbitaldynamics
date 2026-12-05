defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationProductIdentityPayloadFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationIdentityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationProductIdentityPayloadGroups

  def payload(row) do
    row
    |> TimelineDiffObservationProductIdentityPayloadGroups.identity_group("collection")
    |> Map.merge(
      TimelineDiffObservationProductIdentityPayloadGroups.identity_group(
        row,
        "product"
      )
    )
    |> Map.merge(TimelineDiffObservationProductIdentityPayloadGroups.product_ids_group(row))
    |> Map.merge(
      TimelineDiffObservationProductIdentityPayloadGroups.identity_group(
        row,
        "payload"
      )
    )
    |> Map.merge(
      TimelineDiffObservationProductIdentityPayloadGroups.identity_group(
        row,
        "instrument"
      )
    )
    |> Map.put(
      "observation_identity_mismatch_fields",
      TimelineDiffObservationIdentityFields.observation_product_identity_mismatch_fields(row)
    )
  end
end
