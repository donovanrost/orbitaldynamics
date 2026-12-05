defmodule OrbitalDynamics.CampaignEvidence.Families.Freshness.RiskContext do
  @moduledoc """
  The risk-context declaration of the freshness family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "refresh_freshness_",
      match: [
        %{"feedback_scope" => "refresh_freshness"},
        %{"type" => "refresh_freshness_pressure"}
      ],
      fields: [
        {"statuses", "freshness_status"},
        {"state_quality_statuses", "state_quality_status"},
        {"accepted_snapshot_age_values_s", "accepted_snapshot_age_s"},
        {"horizon_start_offset_values_s", "horizon_start_offset_s"},
        {"max_snapshot_age_values_s", "max_snapshot_age_s"},
        {"max_horizon_start_offset_values_s", "max_horizon_start_offset_s"},
        {"stale_reason_ids", ["stale_reasons"]},
        {"unknown_reason_ids", ["unknown_reasons"]},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
