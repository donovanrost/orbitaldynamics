defmodule Orbital.CampaignEvidence.Families.CandidateRejection.Collect do
  @moduledoc """
  Candidate rejection reports (`candidate_rejection_report.v2`).
  """

  alias Orbital.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["candidate_rejection_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "candidate_rejection_report.v2"]}]}]
      },
      planner: %{keys: keys, order: :key_major, fallback: [hd(keys)]}
    }
  end
end
