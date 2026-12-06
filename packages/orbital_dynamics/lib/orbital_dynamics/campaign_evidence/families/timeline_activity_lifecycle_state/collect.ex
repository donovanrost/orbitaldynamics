defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityLifecycleState.Collect do
  @moduledoc """
  Timeline activity lifecycle states (`timeline_activity_lifecycle_state.v2`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @contract "timeline_activity_lifecycle_state.v2"

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_activity_lifecycle_state"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        rules: [
          {:report,
           [
             {:field_in, "schema_contract", [@contract]},
             {:field_in, "model", ["artifact_only_timeline_activity_lifecycle_state"]}
           ]}
        ]
      },
      planner: %{prior_lists: true, keys: keys, self: {@contract, :inherit}}
    }
  end
end
