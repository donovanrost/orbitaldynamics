defmodule OrbitalDynamics.CampaignEvidence.Families.PolicyEscalation.HandoffRows do
  @moduledoc "The Cadence import manifest row of a policy escalation review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("policy_escalation", "review_policy_escalation", nil,
          has_import: false
        ) ++
          [
            {"import_status",
             {:call, :adapter_import_status,
              [{:const, "present"}, {:default, "approval_status", "operator_review_required"}]}},
            {"cadence_import_status", {:const, "present"}}
          ],
      passthrough: [
        "source",
        "subject_id",
        "required_operator_action",
        "reason",
        "policy_bundle_id",
        "policy_bundle_provenance",
        "policy_bundle_provenance_source",
        "policy_bundle_adapter",
        "policy_bundle_organization_id",
        "policy_bundle_policy_source",
        "rule_id",
        "escalation_level",
        "escalation_queue",
        "escalation_role",
        "required_authority",
        "sla_s",
        "source_policy_escalation",
        "source_policy_decision"
      ]
    }
  end
end
