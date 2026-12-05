defmodule OrbitalDynamics.ManeuverReview.RecommendationSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "maneuver_recommendation.v1",
    family: "maneuver_recommendation",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :id, :stable_id, required: true
  field :scenario_id, :stable_id, required: true
  field :type, :string, required: true
  field :epoch_s, :number, required: true
  field :frame, :string, required: true
  field :delta_v_km_s, vector(3), required: true
  field :maneuver_model, :string, required: true
  field :assumptions, :map, required: true
  field :delta_v_magnitude_km_s, :number
  field :epoch_scale, :string

  field :model_limits,
        list_of(
          enum([
            "impulsive_burn_only",
            "recommendation_only_no_command_execution",
            "no_finite_burn_model",
            "requires_operator_review_before_execution"
          ])
        )

  field :validation_level, :string

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.ManeuverRecommendationContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.ManeuverReviewCapabilityContext.maneuver_recommendation_model_limits()
      )
end
