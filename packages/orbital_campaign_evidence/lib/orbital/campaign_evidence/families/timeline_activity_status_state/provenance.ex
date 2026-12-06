defmodule Orbital.CampaignEvidence.Families.TimelineActivityStatusState.Provenance do
  @moduledoc """
  The provenance stage of the timeline activity status state family (see
  `Orbital.CampaignEvidence.Families.TimelineActivitySingleState.Provenance`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.TimelineActivitySingleState

  @doc "The provenance declaration."
  def declaration do
    Orbital.CampaignEvidence.Families.TimelineActivitySingleState.Provenance.declaration(%{
      id: :timeline_activity_status_state,
      family: "timeline_activity_status_state",
      contract: "timeline_activity_status_state.v1",
      source_model: "artifact_only_timeline_activity_status_state",
      application_boundary: "activity_status_state_application"
    })
  end
end
