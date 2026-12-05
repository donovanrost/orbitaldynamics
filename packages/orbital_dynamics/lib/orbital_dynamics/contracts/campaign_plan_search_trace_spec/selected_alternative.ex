defmodule OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.SelectedAlternative do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :generation_index, :integer, required: true, min: 0
  field :parameters, map_of(:number), required: true, schema: %{"minProperties" => 1}
  field :move, :map, required: true
  field :score_terms, map_of(:number), required: true, schema: %{"minProperties" => 1}
  field :score, :number, required: true
  field :rank, :integer, required: true, min: 1, nullable: true

  field :candidate_feasibility, :map,
    required: true,
    schema: %{
      "additionalProperties" => true,
      "required" => [
        "schema_contract",
        "mode",
        "alternative_id",
        "parameter_revision",
        "parameter_content_identity",
        "source_evidence_registry_id",
        "spacecraft_id",
        "status",
        "eligible",
        "evidence_bindings",
        "threshold_evaluations",
        "blocker_reasons",
        "blockers",
        "model_limits"
      ]
    }

  field :score_delta_from_seed, :number, required: true
  field :selected, :boolean, required: true
  field :selection_explanation, :string, required: true
end
