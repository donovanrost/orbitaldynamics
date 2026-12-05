defmodule OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.Provenance do
  @moduledoc """
  The provenance stage of the maneuver review family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    maneuver_success_feedback_count execution_uncertainty_declared_count
    execution_uncertainty_missing_count
  )
  @uncertainty ~w(execution_uncertainty_declared_count execution_uncertainty_missing_count)

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "maneuver_review_report",
      name: "maneuver_review",
      replay: %{
        contract: "maneuver_review_report.v1",
        assumptions: ["maneuver_execution", "candidate_selection", :import_approval],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             [
               {"maneuver_id_counts", :map},
               {"required_operator_action_counts", :map},
               {"input_keys", :list}
             ]}
        ],
        flags: [
          {:routing, [{:nonempty_map, "maneuver_id_counts"}]},
          {:action, [{:nonempty_map, "required_operator_action_counts"}]},
          {"branch_local_maneuver_review_pressure",
           [
             {:positive_sum, @counts},
             {:nonempty_list, "input_keys"},
             {:flag, :routing},
             {:flag, :action}
           ]},
          {"branch_local_maneuver_feedback_pressure",
           [
             {:positive, "maneuver_success_feedback_count"},
             {:member, "input_keys", "maneuver_success_rate"}
           ]},
          {"branch_local_maneuver_routing_pressure", [{:flag, :routing}]},
          {"branch_local_maneuver_action_pressure", [{:flag, :action}]},
          {"branch_local_execution_uncertainty_pressure",
           [
             {:positive_sum, @uncertainty},
             {:member, "input_keys", "maneuver_execution_uncertainty"}
           ]}
        ]
      },
      projection: %{
        prefix: "source_report_maneuver_review_",
        identity: true,
        flags: ~w(
          branch_local_maneuver_review_pressure branch_local_maneuver_feedback_pressure
          branch_local_maneuver_routing_pressure branch_local_maneuver_action_pressure
          branch_local_execution_uncertainty_pressure
        ),
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [
              {"input_keys", :merge_string_lists},
              {"maneuver_id_counts", :merge_count_maps},
              {"required_operator_action_counts", :merge_count_maps}
            ]
      }
    }
  end
end
