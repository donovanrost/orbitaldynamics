defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.Provenance do
  @moduledoc """
  The provenance stage of the timeline diff family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @duplicate_counts ~w(
    duplicate_timeline_identity_count duplicate_source_timeline_identity_count
    duplicate_replacement_timeline_identity_count
  )
  @removed_counts ~w(removed_downlink_count removed_observation_count)
  @changed_counts ~w(
    changed_downlink_shortfall_count changed_contact_feedback_count changed_observation_count
    changed_observation_quality_feedback_count changed_command_feedback_count
    changed_maneuver_feedback_count
  )
  @counts @duplicate_counts ++ @removed_counts ++ @changed_counts
  @maps ~w(
    diff_status_counts required_operator_action_counts
    duplicate_timeline_identity_scope_counts source_activity_id_counts
    replacement_activity_id_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_diff_report",
      name: "timeline_diff",
      replay: %{
        contract: "timeline_diff_report.v1",
        assumptions: ["timeline_mutation", "candidate_selection", :import_approval],
        steps: [{:copy, Enum.map(@counts, &{&1, :integer}) ++ Enum.map(@maps, &{&1, :map})}],
        flags: [
          {:duplicate,
           [
             {:positive_sum, @duplicate_counts},
             {:nonempty_map, "duplicate_timeline_identity_scope_counts"}
           ]},
          {:routing,
           [{:any_nonempty_map, ["source_activity_id_counts", "replacement_activity_id_counts"]}]},
          {:review, [{:nonempty_map, "required_operator_action_counts"}]},
          {"branch_local_timeline_diff_pressure",
           [
             {:flag, :duplicate},
             {:positive_sum, @removed_counts ++ @changed_counts},
             {:nonempty_map, "diff_status_counts"},
             {:flag, :review},
             {:flag, :routing}
           ]},
          {"branch_local_duplicate_identity_pressure", [{:flag, :duplicate}]},
          {"branch_local_removed_activity_pressure", [{:positive_sum, @removed_counts}]},
          {"branch_local_changed_activity_pressure", [{:positive_sum, @changed_counts}]},
          {"branch_local_activity_routing_pressure", [{:flag, :routing}]},
          {"branch_local_operator_review_pressure", [{:flag, :review}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_diff_",
        flags: ~w(
          branch_local_timeline_diff_pressure branch_local_duplicate_identity_pressure
          branch_local_removed_activity_pressure branch_local_changed_activity_pressure
          branch_local_activity_routing_pressure branch_local_operator_review_pressure
        ),
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [
              {"status_counts", :merge_count_maps, "diff_status_counts"},
              {"required_operator_action_counts", :merge_count_maps},
              {"duplicate_timeline_identity_scope_counts", :merge_count_maps},
              {"source_activity_id_counts", :merge_count_maps},
              {"replacement_activity_id_counts", :merge_count_maps}
            ]
      }
    }
  end
end
