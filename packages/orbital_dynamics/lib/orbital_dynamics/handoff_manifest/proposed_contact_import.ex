defmodule OrbitalDynamics.HandoffManifest.ProposedContactImport do
  @moduledoc false

  alias OrbitalDynamics.HandoffManifest.{JsonNormalization, ManifestBuilder}
  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  def build(contact, opts) do
    contact = JsonNormalization.stringify_keys(contact)
    source_id = Keyword.get(opts, :source_artifact_id, contact["id"])

    ManifestBuilder.build(
      [HandoffRows.build(:proposed_contact, contact, 1)],
      %{
        "source" => "scheduler_handoff.from_proposed_contact",
        "source_artifact_type" => "proposed_contact.v2",
        "source_artifact_id" => source_id
      },
      %{
        "source_artifact_type" => "proposed_contact.v2",
        "source_artifact_id" => source_id || "proposed_contact",
        "row_source" => "proposed_contact",
        "deterministic_ordering" => "single proposed contact"
      }
    )
  end
end
