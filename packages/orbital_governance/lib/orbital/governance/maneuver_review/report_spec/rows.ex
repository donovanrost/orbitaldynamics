defmodule Orbital.Governance.ManeuverReview.ReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:id, :stable_id, required: true)
  field(:rank, :integer, required: true)
  field(:maneuver_id, :stable_id, required: true)
  field(:scenario_id, :stable_id, required: true)
  field(:maneuver_type, :string, required: true)
  field(:epoch_s, :number, required: true)
  field(:frame, :string, required: true)
  field(:delta_v_km_s, vector(3), required: true)
  field(:maneuver_model, :string, required: true)
  field(:approval_status, :string, required: true)
  field(:required_operator_action, :string, required: true)
  field(:reason, :string, required: true)
  field(:execution_boundary, :string, required: true)
  field(:source_recommendation, :map, required: true)
  field(:delta_v_magnitude_km_s, :number)
  field(:epoch_scale, :string)
  field(:execution_uncertainty_status, :string)
  field(:policy_decision, nested(Orbital.Governance.ManeuverReview.ReportSpec.PolicyDecision))
end
