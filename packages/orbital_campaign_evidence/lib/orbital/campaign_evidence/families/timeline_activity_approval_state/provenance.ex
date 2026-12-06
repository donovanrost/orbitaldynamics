defmodule Orbital.CampaignEvidence.Families.TimelineActivityApprovalState.Provenance do
  @moduledoc """
  The provenance stage of the timeline activity approval state family (see
  `Orbital.CampaignEvidence.Families.TimelineActivitySingleState.Provenance`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.TimelineActivitySingleState

  @doc "The provenance declaration."
  def declaration do
    Orbital.CampaignEvidence.Families.TimelineActivitySingleState.Provenance.declaration(%{
      id: :timeline_activity_approval_state,
      family: "timeline_activity_approval_state",
      contract: "timeline_activity_approval_state.v1",
      source_model: "artifact_only_timeline_activity_approval_state",
      application_boundary: "activity_approval_state_application"
    })
  end
end
