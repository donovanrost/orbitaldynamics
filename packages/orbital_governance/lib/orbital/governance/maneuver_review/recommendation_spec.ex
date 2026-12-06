defmodule Orbital.Governance.ManeuverReview.RecommendationSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "maneuver_recommendation.v1",
    family: "maneuver_recommendation",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field(:id, :stable_id, required: true)
  field(:scenario_id, :stable_id, required: true)
  field(:type, :string, required: true)
  field(:epoch_s, :number, required: true)
  field(:frame, :string, required: true)
  field(:delta_v_km_s, vector(3), required: true)
  field(:maneuver_model, :string, required: true)
  field(:assumptions, :map, required: true)
  field(:delta_v_magnitude_km_s, :number)
  field(:epoch_scale, :string)

  field(
    :model_limits,
    list_of(
      enum([
        "impulsive_burn_only",
        "recommendation_only_no_command_execution",
        "no_finite_burn_model",
        "requires_operator_review_before_execution"
      ])
    )
  )

  field(:validation_level, :string)

  # Cross-field checks live in `Checks`; the primitive field checks derived above run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Governance.ManeuverReview.RecommendationSpec.Checks.validate(
        [],
        path,
        artifact,
        Orbital.Governance.ManeuverReview.recommendation_model_limits()
      )
end
