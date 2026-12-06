defmodule OrbitalDynamics.Contracts.ProposedContactContracts do
  @moduledoc false

  # `proposed_contact.v2` is the spec `OrbitalDynamics.CampaignPlanner.ProposedContactSpec`;
  # this entry point validates a contact embedded in a campaign plan through the catalogue
  # (campaign validators still take it as a callback until C5f/C6 convert them).

  def validate(issues, path, contact),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, "proposed_contact.v2", contact)
end
