defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.Provenance do
  @moduledoc """
  The provenance stage of the timeline publication family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    dependency_impact_row_count timeline_diff_row_count timeline_diff_changed_count
    timeline_diff_review_required_count
  )
  @maps ~w(
    source_summary_model_counts source_summary_schema_contract_counts publication_status_counts
    downstream_invalidation_status_counts dependency_impact_status_counts
    publication_authority_counts source_artifact_type_counts changed_field_counts
    timeline_ids_by_changed_field
  )
  # Map fields whose non-map values become `%{}`.
  @coerced_maps ~w(downstream_invalidation_reason_counts invalidated_downstream_product_ids_by_reason)
  @publication_lists ~w(
    publication_ids source_artifact_ids supersedes_artifact_ids downstream_product_ids
  )
  @dependency_lists ~w(
    impacted_source_activity_ids impacted_source_timeline_ids dependent_activity_ids
    dependent_timeline_ids source_dependent_activity_ids source_dependent_timeline_ids
    replacement_dependent_activity_ids replacement_dependent_timeline_ids
    impacted_dependency_activity_ids impacted_dependency_timeline_ids
    impacted_exclusive_with_activity_ids impacted_exclusive_with_timeline_ids
  )
  @lists @publication_lists ++
           @dependency_lists ++
           ~w(invalidated_downstream_product_ids changed_timeline_ids review_timeline_ids)

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_publication_summary",
      name: "timeline_publication",
      replay: %{
        contract: "timeline_publication_summary.v1",
        assumptions: [
          "publication_execution",
          "notification_delivery",
          "timeline_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@maps, &{&1, :map}) ++
             Enum.map(@coerced_maps, &{&1, :strict_map}) ++ Enum.map(@lists, &{&1, :list})}
        ],
        flags: [
          {:dependency,
           [
             {:positive, "dependency_impact_row_count"},
             {:any_nonempty_list, @dependency_lists},
             {:positive_at, "dependency_impact_status_counts", "review_required"}
           ]},
          {:changed_field,
           [
             {:positive_sum, ["timeline_diff_row_count", "timeline_diff_changed_count"]},
             {:nonempty_map, "changed_field_counts"},
             {:nonempty_list, "changed_timeline_ids"},
             {:nonempty_map, "timeline_ids_by_changed_field"}
           ]},
          {:invalidation,
           [
             {:nonempty_list, "invalidated_downstream_product_ids"},
             {:any_nonempty_map,
              [
                "downstream_invalidation_reason_counts",
                "invalidated_downstream_product_ids_by_reason"
              ]},
             {:positive_at, "downstream_invalidation_status_counts", "invalidated"},
             {:positive_at, "publication_status_counts",
              "published_with_downstream_invalidations"}
           ]},
          {:review,
           [
             {:positive, "timeline_diff_review_required_count"},
             {:nonempty_list, "review_timeline_ids"},
             {:positive_at, "publication_status_counts", "review_required"},
             {:flag, :dependency}
           ]},
          {:publication,
           [
             {:positive, "source_report_row_count"},
             {:any_nonempty_map,
              ~w(publication_status_counts publication_authority_counts source_artifact_type_counts)},
             {:any_nonempty_list, @publication_lists}
           ]},
          {"branch_local_timeline_publication_pressure",
           [
             {:flag, :publication},
             {:flag, :dependency},
             {:flag, :changed_field},
             {:flag, :invalidation},
             {:flag, :review}
           ]},
          {"branch_local_timeline_publication_dependency_pressure", [{:flag, :dependency}]},
          {"branch_local_timeline_publication_changed_field_pressure", [{:flag, :changed_field}]},
          {"branch_local_timeline_publication_invalidation_pressure", [{:flag, :invalidation}]},
          {"branch_local_timeline_publication_review_pressure", [{:flag, :review}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_publication_",
        identity: true,
        flags: [
          "branch_local_timeline_publication_pressure",
          {"branch_local_dependency_pressure",
           "branch_local_timeline_publication_dependency_pressure"},
          {"branch_local_changed_field_pressure",
           "branch_local_timeline_publication_changed_field_pressure"},
          {"branch_local_invalidation_pressure",
           "branch_local_timeline_publication_invalidation_pressure"},
          {"branch_local_review_pressure", "branch_local_timeline_publication_review_pressure"}
        ],
        fields:
          [
            {"source_summary_model_counts", :merge_count_maps},
            {"source_summary_schema_contract_counts", :merge_count_maps},
            {"status_counts", :merge_count_maps, "publication_status_counts"},
            {"downstream_invalidation_status_counts", :merge_count_maps},
            {"downstream_invalidation_reason_counts", :merge_count_maps},
            {"dependency_impact_status_counts", :merge_count_maps},
            {"authority_counts", :merge_count_maps, "publication_authority_counts"},
            {"source_artifact_type_counts", :merge_count_maps},
            {"ids", :merge_string_lists, "publication_ids"},
            {"source_artifact_ids", :merge_string_lists},
            {"supersedes_artifact_ids", :merge_string_lists},
            {"downstream_product_ids", :merge_string_lists},
            {"invalidated_downstream_product_ids", :merge_string_lists},
            {"invalidated_downstream_product_ids_by_reason", :merge_string_list_maps},
            {"dependency_impact_row_count", :count},
            {"diff_row_count", :count, "timeline_diff_row_count"},
            {"diff_changed_count", :count, "timeline_diff_changed_count"},
            {"diff_review_required_count", :count, "timeline_diff_review_required_count"},
            {"changed_field_counts", :merge_count_maps},
            {"changed_timeline_ids", :merge_string_lists},
            {"review_timeline_ids", :merge_string_lists},
            {"timeline_ids_by_changed_field", :merge_string_list_maps}
          ] ++ Enum.map(@dependency_lists, &{&1, :merge_string_lists})
      }
    }
  end
end
