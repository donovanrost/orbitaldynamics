defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.CandidateSource do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :candidate_count, :integer, min: 0
  field :generated_at, :string, schema: %{"format" => "date-time"}
  field :invalidated_candidate_count, :integer, min: 0
  field :maneuver_execution_delta_count, :integer, min: 0
  field :operational_feedback_input_keys, list_of(:string)
  field :operational_feedback_trust_boundary_status, :string
  field :refresh_id, :stable_id
  field :scope, :string
  field :snapshot_id, :stable_id

  field :source_operational_feedback_provenance, :object do
    field :input_keys, list_of(:string)
    field :source_path, :string
    field :trust_boundary_status, :string
  end

  field :source_report_input_paths, list_of(:string)
  field :type, :string
end
