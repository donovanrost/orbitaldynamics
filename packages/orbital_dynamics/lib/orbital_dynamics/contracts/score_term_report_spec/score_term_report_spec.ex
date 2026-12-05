defmodule OrbitalDynamics.CampaignPlanner.ScoreTermReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "score_term_report.v1",
    family: "score_term_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()

  field :model,
        enum(
          {OrbitalDynamics.Contracts.CampaignObjectiveReportContracts, :score_term_report_models,
           []}
        ),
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

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.CampaignObjectiveReportContracts.validate_score_term_report(
        [],
        path,
        artifact
      )
end
