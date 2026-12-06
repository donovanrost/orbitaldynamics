defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.Provenance do
  @moduledoc """
  The provenance stage of the timeline integrity family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    timeline_integrity_issue_count timeline_integrity_review_count dependency_issue_count
    exclusivity_issue_count
  )
  @review_maps ~w(
    required_operator_action_counts review_activity_id_counts review_timeline_id_counts
  )
  @dependency_maps ~w(
    missing_dependency_activity_id_counts missing_dependency_timeline_id_counts
    self_dependency_activity_id_counts self_dependency_timeline_id_counts
    dependency_cycle_activity_id_counts dependency_cycle_timeline_id_counts
    dependency_order_violation_activity_id_counts dependency_order_violation_timeline_id_counts
  )
  @exclusivity_maps ~w(
    exclusivity_violation_activity_id_counts exclusivity_violation_timeline_id_counts
    exclusivity_violation_group_counts
  )
  @maps ~w(
          timeline_integrity_status_counts timeline_integrity_issue_type_counts
          operator_action_reason_counts
        ) ++ @review_maps ++ @dependency_maps ++ @exclusivity_maps

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_integrity_report",
      name: "timeline_integrity",
      replay: %{
        contract: "timeline_integrity_report.v2",
        assumptions: ["timeline_mutation", "candidate_selection", :import_approval],
        steps: [{:copy, Enum.map(@counts, &{&1, :integer}) ++ Enum.map(@maps, &{&1, :map})}],
        flags: [
          {:dependency,
           [{:positive, "dependency_issue_count"}, {:any_nonempty_map, @dependency_maps}]},
          {:exclusivity,
           [{:positive, "exclusivity_issue_count"}, {:any_nonempty_map, @exclusivity_maps}]},
          {:review,
           [{:positive, "timeline_integrity_review_count"}, {:any_nonempty_map, @review_maps}]},
          {"branch_local_timeline_integrity_pressure",
           [
             {:positive, "timeline_integrity_issue_count"},
             {:any_nonempty_map,
              ["timeline_integrity_status_counts", "timeline_integrity_issue_type_counts"]},
             {:flag, :review},
             {:flag, :dependency},
             {:flag, :exclusivity}
           ]},
          {"branch_local_timeline_integrity_review_pressure", [{:flag, :review}]},
          {"branch_local_dependency_integrity_pressure", [{:flag, :dependency}]},
          {"branch_local_exclusivity_integrity_pressure", [{:flag, :exclusivity}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_integrity_",
        identity: true,
        flags: ~w(
          branch_local_timeline_integrity_pressure branch_local_timeline_integrity_review_pressure
          branch_local_dependency_integrity_pressure branch_local_exclusivity_integrity_pressure
        ),
        fields: [
          {"issue_count", :count, "timeline_integrity_issue_count"},
          {"review_count", :count, "timeline_integrity_review_count"},
          {"dependency_issue_count", :count},
          {"exclusivity_issue_count", :count},
          {"status_counts", :merge_count_maps, "timeline_integrity_status_counts"},
          {"issue_type_counts", :merge_count_maps, "timeline_integrity_issue_type_counts"},
          {"required_operator_action_counts", :merge_count_maps},
          {"review_activity_id_counts", :merge_count_maps},
          {"review_timeline_id_counts", :merge_count_maps},
          {"missing_dependency_activity_id_counts", :merge_count_maps},
          {"missing_dependency_timeline_id_counts", :merge_count_maps},
          {"exclusivity_violation_activity_id_counts", :merge_count_maps},
          {"exclusivity_violation_timeline_id_counts", :merge_count_maps}
        ]
      }
    }
  end
end
