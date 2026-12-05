defmodule OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.Collect do
  @moduledoc """
  Model acceptance reports (`model_acceptance_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["model_acceptance_report"])

    counts =
      ~w(model_count accepted_count review_required_count blocked_count unknown_model_count
         validation_level_counts model_ids_by_status model_ids_by_validation_level
         model_ids_by_intended_use)

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "model_acceptance_report.v1"]},
                [{:present, ~w(intended_use status)}, {:keys, counts}]
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end
end
