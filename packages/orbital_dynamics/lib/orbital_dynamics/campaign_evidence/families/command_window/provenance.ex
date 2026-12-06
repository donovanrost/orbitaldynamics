defmodule OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Provenance do
  @moduledoc """
  The provenance stage of the command window family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @maps ~w(
    direction_counts activity_ids_by_direction window_ids_by_direction direction_routing
    required_operator_action_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "command_window_report",
      name: "command_window",
      replay: %{
        contract: "command_window_report.v2",
        assumptions: ["command_execution", "candidate_selection", :import_approval],
        steps: [
          {:copy,
           Enum.map(@maps, &{&1, :map}) ++
             [{"command_feedback_count", :integer}, {"input_keys", :list}]}
        ],
        flags: [
          {:feedback, [{:positive, "command_feedback_count"}, {:nonempty_list, "input_keys"}]},
          {"branch_local_command_window_pressure",
           [{:flag, :feedback}, {:any_nonempty_map, @maps}]},
          {"branch_local_command_feedback_pressure", [{:flag, :feedback}]},
          {"branch_local_command_window_action_pressure",
           [{:nonempty_map, "required_operator_action_counts"}]}
        ]
      },
      projection: %{
        prefix: "source_report_command_window_",
        identity: true,
        flags: ~w(
          branch_local_command_window_pressure branch_local_command_feedback_pressure
          branch_local_command_window_action_pressure
        ),
        fields: [
          {"command_feedback_count", :count},
          {"input_keys", :merge_string_lists},
          {"direction_counts", :merge_count_maps},
          {"activity_ids_by_direction", :merge_string_list_maps},
          {"window_ids_by_direction", :merge_string_list_maps},
          {"direction_routing", :field},
          {"required_operator_action_counts", :merge_count_maps}
        ]
      }
    }
  end
end
