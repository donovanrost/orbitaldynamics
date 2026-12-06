defmodule OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.Collect do
  @moduledoc """
  Validation safety case summaries (`validation_safety_case_summary.v2`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["validation_safety_case_summary"])

    counts =
      ~w(evidence_count evidence_status_counts evidence_refs_by_status evidence_refs_by_contract
         blocked_evidence_count review_required_evidence_count accepted_evidence_count)

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "validation_safety_case_summary.v2"]},
                [{:present, ["status"]}, {:keys, counts}]
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end
end
