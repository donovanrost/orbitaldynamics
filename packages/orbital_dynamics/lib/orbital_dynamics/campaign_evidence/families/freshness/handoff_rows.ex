defmodule OrbitalDynamics.CampaignEvidence.Families.Freshness.HandoffRows do
  @moduledoc "The Cadence import manifest row of a freshness review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("freshness_review", "review_refresh_freshness", "present",
          has_import: false
        ) ++
          [
            {"refresh_gate", {:const, "accepted_state_freshness"}},
            {"refresh_gate_status", "freshness_status"},
            {"freshness_reason_count",
             {:fun,
              fn row ->
                length(List.wrap(row["stale_reasons"])) +
                  length(List.wrap(row["unknown_reasons"]))
              end}},
            {"stale_reasons", {:fun, &List.wrap(&1["stale_reasons"])}},
            {"unknown_reasons", {:fun, &List.wrap(&1["unknown_reasons"])}}
          ],
      passthrough: [
        "subject_id",
        "branch_id",
        "source",
        "reason",
        "required_operator_action",
        "freshness_status",
        "generated_at",
        "accepted_at",
        "accepted_state_quality_level",
        "allowed_state_quality_levels",
        "state_quality_status",
        "current_epoch_s",
        "horizon_starts_at_s",
        "accepted_snapshot_age_s",
        "horizon_start_offset_s",
        "max_snapshot_age_s",
        "max_horizon_start_offset_s",
        "source_freshness_report"
      ]
    }
  end
end
