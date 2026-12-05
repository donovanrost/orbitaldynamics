defmodule OrbitalDynamics.CampaignPlanner.ObjectiveTradeoffReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "objective_tradeoff_report.v1",
    family: "objective_tradeoff_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()

  field :model,
        enum([
          "ranked_timeline_score_term_tradeoffs",
          "repair_score_term_tradeoffs",
          "strategy_branch_score_term_tradeoffs"
        ]),
        required: true

  field :objective, :string, required: true
  field :ranking_count, :integer, required: true, min: 0
  field :score_term_keys, list_of(:string), required: true

  field :tradeoffs, list_of(:object), required: true do
    field :rank, :integer, required: true
    field :scenario_id, :stable_id, required: true
    field :score, :number, required: true
    field :score_delta_from_selected, :number, required: true
    field :activity_count, :integer, required: true, min: 0
    field :score_terms, map_of(:number), required: true
    field :activity_ids, list_of(:string), required: true
    field :selected_contact_count, :integer, min: 0
    field :selected_observation_count, :integer, min: 0
  end

  field :assumptions, :map, required: true

  field :model_limits,
        list_of(enum({OrbitalDynamics.CampaignPlanner, :score_report_model_limits, []})),
        const: {:source, {OrbitalDynamics.CampaignPlanner, :score_report_model_limits, []}},
        const_message: "must match score report model limits"

  field :policy, :map, schema: %{"additionalProperties" => true}

  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.CampaignPlanner.ObjectiveTradeoffReportSpec.Checks.validate(
        [],
        path,
        artifact
      )
end
