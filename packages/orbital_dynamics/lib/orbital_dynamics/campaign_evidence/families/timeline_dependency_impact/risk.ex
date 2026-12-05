defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.Risk do
  @moduledoc """
  The risk of a timeline_dependency_impact provenance summary: timeline dependency-impact pressure.
  """

  @copied ~w(
    changed_source_activity_count changed_source_timeline_count
    dependency_impact_scope_counts dependency_impact_status_counts
    required_operator_action_counts source_report_row_count trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_timeline_dependency_impact_pressure"}]],
      suppressed_by: {:ref, :timeline_dependency_impact},
      rows: [
        %{
          name: :timeline_dependency_impact,
          copy: @copied,
          keys: %{
            "dependent_activity_ids" => "dependent_activity_id_counts",
            "dependent_timeline_ids" => "dependent_timeline_id_counts",
            "impacted_dependency_activity_ids" => "impacted_dependency_activity_id_counts",
            "impacted_dependency_timeline_ids" => "impacted_dependency_timeline_id_counts",
            "impacted_exclusive_with_activity_ids" => "impacted_exclusive_activity_id_counts",
            "impacted_exclusive_with_timeline_ids" => "impacted_exclusive_timeline_id_counts",
            "impacted_source_activity_ids" => "impacted_source_activity_id_counts",
            "impacted_source_timeline_ids" => "impacted_source_timeline_id_counts",
            "required_operator_actions" => "required_operator_action_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_dependency_impact"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_dependency_impact_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline dependency-impact replay reports changed-source, dependency, exclusivity, or operator-review pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_dependency_impact"}
          }
        }
      ]
    }
  end
end
