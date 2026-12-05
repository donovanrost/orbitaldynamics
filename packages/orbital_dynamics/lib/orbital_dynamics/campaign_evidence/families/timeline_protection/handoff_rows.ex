defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineProtection.HandoffRows do
  @moduledoc "The Cadence import manifest row of a timeline protection review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("timeline_protection", "review_timeline_protection", "present",
          has_import: false
        ),
      passthrough: [
        "subject_id",
        "activity_id",
        "required_operator_action",
        "reason",
        "protection_category",
        "protection_decision",
        "source_timeline_protection"
      ]
    }
  end
end
