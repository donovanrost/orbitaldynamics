defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.Provenance do
  @moduledoc """
  The provenance stage of the timeline dependency impact family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    source_activity_count replacement_activity_count changed_source_activity_count
    changed_source_timeline_count dependent_activity_count source_dependent_activity_count
    replacement_dependent_activity_count
  )
  @maps ~w(
    dependency_impact_status_counts dependency_impact_scope_counts
    required_operator_action_counts impacted_source_activity_id_counts
    impacted_source_timeline_id_counts impacted_dependency_activity_id_counts
    impacted_dependency_timeline_id_counts impacted_exclusive_activity_id_counts
    impacted_exclusive_timeline_id_counts dependent_activity_id_counts
    dependent_timeline_id_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_dependency_impact_summary",
      name: "timeline_dependency_impact",
      replay: %{
        contract: "timeline_dependency_impact_summary.v2",
        assumptions: ["timeline_mutation", "candidate_selection", :import_approval],
        steps: [{:copy, Enum.map(@counts, &{&1, :integer}) ++ Enum.map(@maps, &{&1, :map})}],
        flags: [
          {:changed_source,
           [
             {:positive_sum, ["changed_source_activity_count", "changed_source_timeline_count"]},
             {:any_nonempty_map,
              ["impacted_source_activity_id_counts", "impacted_source_timeline_id_counts"]}
           ]},
          {:dependency,
           [
             {:any_nonempty_map,
              ["impacted_dependency_activity_id_counts", "impacted_dependency_timeline_id_counts"]}
           ]},
          {:exclusivity,
           [
             {:any_nonempty_map,
              ["impacted_exclusive_activity_id_counts", "impacted_exclusive_timeline_id_counts"]}
           ]},
          {:dependent_activity,
           [
             {:positive_sum, ~w(dependent_activity_count source_dependent_activity_count
                 replacement_dependent_activity_count)},
             {:any_nonempty_map, ["dependent_activity_id_counts", "dependent_timeline_id_counts"]}
           ]},
          {:review,
           [
             {:positive_at, "dependency_impact_status_counts", "review_required"},
             {:map_except, "required_operator_action_counts", ["none"]}
           ]},
          {"branch_local_timeline_dependency_impact_pressure",
           [
             {:positive, "source_report_row_count"},
             {:flag, :changed_source},
             {:flag, :dependency},
             {:flag, :exclusivity},
             {:flag, :dependent_activity},
             {:flag, :review},
             {:positive_sum, ["source_activity_count", "replacement_activity_count"]},
             {:any_nonempty_map,
              ["dependency_impact_status_counts", "dependency_impact_scope_counts"]}
           ]},
          {"branch_local_changed_source_pressure", [{:flag, :changed_source}]},
          {"branch_local_dependency_pressure", [{:flag, :dependency}]},
          {"branch_local_exclusivity_pressure", [{:flag, :exclusivity}]},
          {"branch_local_dependent_activity_pressure", [{:flag, :dependent_activity}]},
          {"branch_local_operator_review_pressure", [{:flag, :review}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_dependency_impact_",
        identity: true,
        flags: ~w(
          branch_local_timeline_dependency_impact_pressure branch_local_changed_source_pressure
          branch_local_dependency_pressure branch_local_exclusivity_pressure
          branch_local_dependent_activity_pressure branch_local_operator_review_pressure
        ),
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [
              {"status_counts", :merge_count_maps, "dependency_impact_status_counts"},
              {"scope_counts", :merge_count_maps, "dependency_impact_scope_counts"}
            ] ++
            Enum.map(
              @maps -- ~w(dependency_impact_status_counts dependency_impact_scope_counts),
              &{&1, :merge_count_maps}
            )
      }
    }
  end
end
