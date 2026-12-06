defmodule OrbitalDynamics.CampaignPlanner.ScoreTermReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "score_term_report.v1",
    family: "score_term_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()

  field :model,
        enum([
          "ranked_timeline_score_terms",
          "repair_score_terms",
          "strategy_branch_score_terms"
        ]),
        required: true

  field :source, :string, required: true
  field :row_count, :integer, required: true, min: 0
  field :score_term_keys, list_of(:string), required: true

  field :rows, list_of(:object), required: true do
    field :id, :stable_id, required: true
    field :rank, :integer, required: true
    field :scenario_id, :stable_id, required: true
    field :term_key, :string, required: true
    field :value, :number, required: true
    field :timeline_score, :number, required: true
    field :selected, :boolean, required: true
  end

  field :assumptions, :map, required: true

  field :model_limits,
        list_of(enum({OrbitalDynamics.CampaignPlanner, :score_report_model_limits, []})),
        const: {:source, {OrbitalDynamics.CampaignPlanner, :score_report_model_limits, []}},
        const_message: "must match score report model limits"

  def semantic_checks(artifact, path),
    do: OrbitalDynamics.CampaignPlanner.ScoreTermReportSpec.Checks.validate([], path, artifact)
end
