defmodule Orbital.Campaign.Contracts.ContactIntentContracts do
  @moduledoc false

  # `contact_intent.v2` is the spec `Orbital.Contacts.ContactPlanning.ContactIntent.Spec`; this entry
  # point validates an intent embedded in another artifact through the catalogue (campaign
  # validators still take it as a callback until C5f/C6 convert them).

  def validate(issues, path, intent),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, "contact_intent.v2", intent)
end
