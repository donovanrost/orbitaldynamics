defmodule OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Collect do
  @moduledoc """
  Command window reports (`command_window_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  @row_defaults ~w(activity_type command_success command_result command_success_factor
                   command_success_factor_source)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["command_window_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "command_window_report.v1"]}]}],
        build_order: :direct_first,
        review: %{
          type: "command_window_review",
          action: "review_command_window",
          rows_key: "source_command_window",
          embedded: ["source_command_window"],
          defaults:
            [{"activity_id", ["activity_id", "subject_id"]}, {"timeline_id", ["timeline_id"]}] ++
              Enum.map(@row_defaults, &{&1, [&1]}) ++
              [{"activity_context", ["source_activity_context", "import_activity_context"]}],
          row: &feedback_row/1,
          report: %{
            fields: %{"schema_contract" => "command_window_report.v1"},
            rows: {"rows", "window_count"},
            counts: [{"required_operator_action_counts", "required_operator_action", :values}]
          }
        }
      },
      planner: %{keys: keys, order: :key_major}
    }
  end

  defp feedback_row(row),
    do: if(OperationalFeedback.command_window_feedback_key(row) not in [nil, ""], do: row)
end
