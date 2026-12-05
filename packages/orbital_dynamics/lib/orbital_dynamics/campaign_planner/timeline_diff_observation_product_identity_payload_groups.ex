defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationProductIdentityPayloadGroups do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationIdentityFields

  def identity_group(row, field) do
    id_field = "#{field}_id"

    %{
      id_field =>
        TimelineDiffObservationIdentityFields.observation_identity_id(
          row,
          "realized",
          field
        ),
      "planned_#{id_field}" =>
        TimelineDiffObservationIdentityFields.observation_identity_id(
          row,
          "planned",
          field
        ),
      "realized_#{id_field}" =>
        TimelineDiffObservationIdentityFields.observation_identity_id(
          row,
          "realized",
          field
        ),
      "#{field}_match_status" =>
        TimelineDiffObservationIdentityFields.observation_product_identity_match_status(
          row,
          field
        )
    }
  end

  def product_ids_group(row) do
    %{
      "product_ids" =>
        TimelineDiffObservationIdentityFields.observation_identity_ids(
          row,
          "realized",
          "product"
        ),
      "planned_product_ids" =>
        TimelineDiffObservationIdentityFields.observation_identity_ids(
          row,
          "planned",
          "product"
        ),
      "realized_product_ids" =>
        TimelineDiffObservationIdentityFields.observation_identity_ids(
          row,
          "realized",
          "product"
        ),
      "product_ids_match_status" =>
        TimelineDiffObservationIdentityFields.observation_product_identity_match_status(
          row,
          "product_ids"
        )
    }
  end
end
