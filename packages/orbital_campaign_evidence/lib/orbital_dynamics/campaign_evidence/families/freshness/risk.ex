defmodule OrbitalDynamics.CampaignEvidence.Families.Freshness.Risk do
  @moduledoc """
  The risk of a freshness provenance summary: stale or unknown state-quality pressure.
  """

  alias Orbital.Lineage.{Flags, Risk}
  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity

  @copied ~w(
    branch_local_freshness_pressure branch_local_stale_pressure
    branch_local_unknown_pressure source_report_count source_report_paths
    source_report_row_count stale_reason_count stale_reason_counts status_counts
    trust_boundaries trust_boundary_status unknown_reason_count unknown_reason_counts
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_freshness_pressure"},
          {true, "branch_local_stale_pressure"},
          {true, "branch_local_unknown_pressure"},
          {:positive, "stale_reason_count"},
          {:positive, "unknown_reason_count"}
        ]
      ],
      suppressed_by: {:ref, :refresh_freshness},
      rows: [
        %{
          name: :freshness,
          copy: @copied,
          bind: [
            statuses: {:fun, &statuses/1},
            status:
              {:priority, {:bound, :statuses},
               ["stale", "unknown", "current"] ++ RiskSeverity.priority()}
          ],
          fields: %{
            "feedback_key" => {:const, "refresh_freshness"},
            "feedback_scope" => {:const, "refresh_freshness"},
            "feedback_source" => {:const, "candidate_source.freshness_replay_summary"},
            "freshness_status" => {:bound, :status},
            "freshness_statuses" => {:bound, :statuses},
            "reason" =>
              {:const,
               "candidate source freshness replay reports stale or unknown state-quality pressure"},
            "severity" =>
              {:if_any_in, [{:bound, :status}], RiskSeverity.validation_high(), {:const, "high"},
               {:const, "medium"}},
            "stale_reasons" =>
              {:union, [{:copy, "stale_reasons"}, {:keys, "stale_reason_counts"}]},
            "state_quality_status" => {:bound, :status},
            "type" => {:const, "refresh_freshness_pressure"},
            "unknown_reasons" =>
              {:union, [{:copy, "unknown_reasons"}, {:keys, "unknown_reason_counts"}]}
          }
        }
      ]
    }
  end

  # The statuses the report lists, the positive reason counts imply and the stale and unknown
  # reasons (or their counts) imply.
  defp statuses(summary) do
    counts =
      for {field, status} <- [
            {"stale_reason_count", "stale"},
            {"unknown_reason_count", "unknown"}
          ],
          Flags.holds?([{:positive, field}], summary),
          do: status

    reasons =
      for {values, status} <- [
            {Map.get(summary, "stale_reasons"), "stale"},
            {Risk.keys(summary, "stale_reason_counts"), "stale"},
            {Map.get(summary, "unknown_reasons"), "unknown"},
            {Risk.keys(summary, "unknown_reason_counts"), "unknown"}
          ],
          values not in [nil, []],
          do: status

    Risk.sorted([Risk.keys(summary, "status_counts"), counts, reasons])
  end
end
