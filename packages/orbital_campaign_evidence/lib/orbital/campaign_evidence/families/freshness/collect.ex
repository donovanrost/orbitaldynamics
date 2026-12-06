defmodule Orbital.CampaignEvidence.Families.Freshness.Collect do
  @moduledoc """
  Freshness reports (`freshness_report.v1`).
  """

  alias Orbital.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["freshness_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "freshness_report.v1"]},
                {:present, ~w(status freshness_status)}
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end
end
