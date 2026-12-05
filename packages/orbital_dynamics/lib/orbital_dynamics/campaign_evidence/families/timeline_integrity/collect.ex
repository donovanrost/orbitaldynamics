defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.Collect do
  @moduledoc """
  Timeline integrity reports (`timeline_integrity_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_integrity_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "timeline_integrity_report.v1"]}]}]
      },
      planner: %{prior_lists: true, keys: keys, self: {"timeline_integrity_report.v1", :as_is}}
    }
  end
end
