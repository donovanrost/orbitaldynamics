defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.CandidateDiffReport do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "candidate_diff_report.v1"

  field :model, :string,
    required: true,
    const: "candidate_id_set_diff_with_semantic_change_reasons"

  field :prior_candidate_count, :integer, required: true, min: 0
  field :refreshed_candidate_count, :integer, required: true, min: 0
  field :retained_candidate_count, :integer, required: true, min: 0
  field :new_candidate_count, :integer, required: true, min: 0
  field :invalidated_candidate_count, :integer, required: true, min: 0

  field :retained_candidates,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.RetainedCandidates)
        ),
        required: true

  field :new_candidates,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.RetainedCandidates)
        ),
        required: true

  field :invalidated_candidates,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.InvalidatedCandidates)
        ),
        required: true

  field :invalid_prior_candidate_input_count, :integer, min: 0
  field :invalid_prior_candidate_input_ids, list_of(:stable_id)

  field :model_limits,
        list_of(enum({Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []}))

  field :source_window_lineage,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.SourceWindowLineage)
        )

  field :valid_prior_candidate_count, :integer, min: 0
end
