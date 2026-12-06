defmodule OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:activity_id, :stable_id)
  field(:approval_status, :string)
  field(:approved, :boolean)
  field(:invalid_activity_input, :boolean)
  field(:invalid_activity_input_reason, :string)
  field(:locked, :boolean)
  field(:protection_category, :string)
  field(:protection_decision, :string)
  field(:reason, :string)
  field(:status, :string)
  field(:timeline_id, :stable_id)

  field :timeline_identity, :object do
    field(:activity_id, :stable_id)
    field(:activity_type, :string)
    field(:scenario_id, :stable_id)
    field(:source_window_id, :stable_id)
    field(:subject_id, :string)
    field(:timeline_id, :stable_id)
  end
end
