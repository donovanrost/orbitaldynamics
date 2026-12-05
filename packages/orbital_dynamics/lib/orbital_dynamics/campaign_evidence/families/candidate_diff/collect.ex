defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.Collect do
  @moduledoc """
  Candidate diff reports (`candidate_diff_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["candidate_diff_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:list, ~w(retained_candidates new_candidates invalidated_candidates)},
                {:contract, [nil, "candidate_diff_report.v1"]}
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major, fallback: [hd(keys)]}
    }
  end
end
