defmodule OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.Risk do
  @moduledoc """
  The risk of a maneuver_review provenance summary: maneuver-review pressure.
  """

  @copied ~w(
    assumptions branch_local_execution_uncertainty_pressure
    branch_local_maneuver_action_pressure branch_local_maneuver_feedback_pressure
    branch_local_maneuver_routing_pressure execution_uncertainty_declared_count
    execution_uncertainty_missing_count input_keys maneuver_id_counts
    maneuver_success_feedback_count required_operator_action_counts source_report_count
    source_report_paths source_report_row_count trust_boundaries trust_boundary_status
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_maneuver_review_pressure"}]],
      suppressed_by: %{"feedback_scope" => "maneuver_review"},
      rows: [
        %{
          name: :maneuver_review,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "maneuver_review"},
            "feedback_source" => {:const, "candidate_source.maneuver_review_replay_summary"},
            "reason" =>
              {:const,
               "candidate source maneuver-review replay reports maneuver feedback, execution-uncertainty, routing, or operator-action pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "maneuver_review_pressure"}
          }
        }
      ]
    }
  end
end
