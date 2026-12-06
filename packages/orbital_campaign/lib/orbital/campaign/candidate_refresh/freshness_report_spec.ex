defmodule Orbital.Campaign.CandidateRefresh.FreshnessReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "freshness_report.v1",
    family: "freshness_report",
    version: 1,
    nested_contracts: []

  field :schema_contract, :string, required: true, const: "freshness_report.v1"
  field :model, :string, required: true, const: "accepted_snapshot_horizon_and_quality_freshness"
  field :generated_at, :string, required: true
  field :accepted_at, :string, required: true
  field :current_epoch_s, :number, required: true, nullable: true
  field :horizon_starts_at_s, :number, required: true, nullable: true
  field :accepted_snapshot_age_s, :number, required: true, nullable: true
  field :horizon_start_offset_s, :number, required: true, nullable: true
  field :max_snapshot_age_s, :number, required: true
  field :max_horizon_start_offset_s, :number, required: true
  field :status, enum(["current", "stale", "unknown"]), required: true
  field :stale_reasons, list_of(:string), required: true

  field :model_limits,
        list_of(enum({Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []})),
        const: {:source, {Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []}},
        const_message: "must match candidate refresh model limits"

  field :accepted_state_quality_level, :string
  field :state_quality_status, :string
  field :allowed_state_quality_levels, list_of(:string)
  field :unknown_reasons, list_of(:string)

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      Orbital.Campaign.CandidateRefresh.FreshnessReportSpec.Checks.validate_semantics(
        [],
        path,
        artifact
      )
end
