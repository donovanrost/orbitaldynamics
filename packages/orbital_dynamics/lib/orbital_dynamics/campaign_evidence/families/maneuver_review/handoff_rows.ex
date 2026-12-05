defmodule OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.HandoffRows do
  @moduledoc "The Cadence import manifest row of a maneuver review review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("maneuver_review", "review_maneuver", "present", has_import: false),
      passthrough: [
        "subject_id",
        "maneuver_id",
        "scenario_id",
        "maneuver_type",
        "epoch_s",
        "epoch_scale",
        "frame",
        "delta_v_km_s",
        "delta_v_magnitude_km_s",
        "maneuver_model",
        "maneuver_success_factor",
        "maneuver_success_factor_source",
        "required_operator_action",
        "reason",
        "execution_boundary",
        "requirement_type",
        "required_authority",
        "policy_bundle_id",
        "rule_id",
        "escalation_level",
        "escalation_queue",
        "escalation_role",
        "sla_s",
        "approval_requirements",
        "approval_rule_matches",
        "source_policy_escalation",
        "source_policy_decision",
        "source_recommendation",
        "source_maneuver_review"
      ]
    }
  end
end
