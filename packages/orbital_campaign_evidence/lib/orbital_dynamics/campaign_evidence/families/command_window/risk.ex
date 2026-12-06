defmodule OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Risk do
  @moduledoc """
  The risk of a command_window provenance summary: command-window pressure.
  """

  @copied ~w(
    activity_ids_by_direction assumptions branch_local_command_feedback_pressure
    branch_local_command_window_action_pressure command_feedback_count direction_counts
    direction_routing input_keys required_operator_action_counts source_report_count
    source_report_paths source_report_row_count trust_boundaries trust_boundary_status
    window_ids_by_direction
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_command_window_pressure"}]],
      suppressed_by: %{"feedback_scope" => "command_window"},
      rows: [
        %{
          name: :command_window,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "command_window"},
            "feedback_source" => {:const, "candidate_source.command_window_replay_summary"},
            "reason" =>
              {:const,
               "candidate source command-window replay reports command feedback, routing, or operator-action pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "command_window_pressure"}
          }
        }
      ]
    }
  end
end
