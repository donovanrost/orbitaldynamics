defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.Collect do
  @moduledoc """
  Timeline lifecycle state summaries (`timeline_lifecycle_state_summary.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @contract "timeline_lifecycle_state_summary.v1"

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_lifecycle_state_summary"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:list, ["rows"]},
                [
                  {:field_in, "model", ["artifact_only_timeline_lifecycle_state_summary"]},
                  {:contract, [nil, @contract]}
                ]
              ]}
           ]}
        ]
      },
      planner: %{
        prior_lists: true,
        keys: keys,
        self: {@contract, :as_is},
        transform: &top_level_trust_boundary/1
      }
    }
  end

  defp top_level_trust_boundary(summary) do
    case summary["trust_boundary"] || get_in(summary, ["provenance", "trust_boundary"]) ||
           get_in(summary, ["metadata", "trust_boundary"]) do
      value when value in [nil, ""] -> summary
      value -> Map.put(summary, "trust_boundary", value)
    end
  end
end
