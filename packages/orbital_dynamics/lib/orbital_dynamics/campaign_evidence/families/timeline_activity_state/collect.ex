defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityState.Collect do
  @moduledoc """
  Timeline activity state, status state and approval state artifacts.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys =
      Collect.keys(
        ~w(timeline_activity_state timeline_activity_status_state timeline_activity_approval_state)
      )

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        rules: [
          {:report,
           [
             {:field_in, "schema_contract",
              ~w(timeline_activity_state.v1 timeline_activity_status_state.v1
                 timeline_activity_approval_state.v1)},
             {:field_in, "model",
              ~w(artifact_only_timeline_activity_state artifact_only_timeline_activity_status_state
                 artifact_only_timeline_activity_approval_state)}
           ]}
        ]
      },
      planner: %{keys: keys}
    }
  end
end
