defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.Collect do
  @moduledoc """
  Operational timeline reports (`operational_timeline_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  @row_defaults ~w(activity_type operational_kind direction ground_station_id target_id
                   contact_success_factor command_success_factor maneuver_success_factor
                   observation_success_factor throughput_completion_fraction)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["operational_timeline_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        scope_copies: {:drop, ["mission_state"]},
        build_order: :direct_first,
        rules: [{:report, [{:rows, [nil, "operational_timeline_report.v1"]}]}],
        review: %{
          type: "operational_timeline_review",
          action: "review_operational_timeline",
          rows_key: "source_operational_timeline",
          embedded: ["source_operational_timeline"],
          defaults:
            [
              {"activity_id", ["activity_id", "subject_id"]},
              {"timeline_id", ["timeline_id", "subject_id"]}
            ] ++
              Enum.map(@row_defaults, &{&1, [&1]}) ++
              [{"activity_context", ["source_activity_context", "import_activity_context"]}],
          row: &feedback_row/1,
          report: %{
            fields: %{
              "schema_contract" => "operational_timeline_report.v1",
              "model" => "preserved_operational_timeline_rows"
            },
            counts: [{"required_operator_action_counts", "required_operator_action", :values}],
            extra: fn rows, _source ->
              for {field, kind} <- [
                    {"contact_count", :contact},
                    {"command_count", :command},
                    {"maneuver_count", :maneuver},
                    {"observation_count", :observation}
                  ],
                  into: %{},
                  do: {field, Enum.count(rows, &feedback_kind?(&1, kind))}
            end
          }
        }
      },
      planner: %{keys: keys, order: :key_major, report_keys: []}
    }
  end

  defp feedback_row(row),
    do: if(OperationalFeedback.operational_timeline_feedback_key(row) not in [nil, ""], do: row)

  defp feedback_kind?(row, :contact),
    do: OperationalFeedback.operational_timeline_contact_feedback_row?(row)

  defp feedback_kind?(row, :command),
    do: OperationalFeedback.operational_timeline_command_feedback_row?(row)

  defp feedback_kind?(row, :maneuver),
    do: OperationalFeedback.operational_timeline_maneuver_feedback_row?(row)

  defp feedback_kind?(row, :observation),
    do: OperationalFeedback.operational_timeline_observation_feedback_row?(row)
end
