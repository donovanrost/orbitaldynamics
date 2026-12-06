defmodule OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:field, :string)
  field(:from, :string)
  field(:from_category, :string)
  field(:operator_action_reason, :string)
  field(:requires_operator_review, :boolean)
  field(:to, :string)
  field(:to_category, :string)
  field(:transition_category, :string)
  field(:transition_type, enum(["added", "removed", "changed"]))
end
