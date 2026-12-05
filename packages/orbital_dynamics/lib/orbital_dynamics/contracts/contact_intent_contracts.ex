defmodule OrbitalDynamics.Contracts.ContactIntentContracts do
  @moduledoc false

  # `contact_intent.v1` is the spec `OrbitalDynamics.Communications.ContactIntent.Spec`; this entry
  # point validates an intent embedded in another artifact through the catalogue (campaign
  # validators still take it as a callback until C5f/C6 convert them).

  def validate(issues, path, intent),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, "contact_intent.v1", intent)
end
