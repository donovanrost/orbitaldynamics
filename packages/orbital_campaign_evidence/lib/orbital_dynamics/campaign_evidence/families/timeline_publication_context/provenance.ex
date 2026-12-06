defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePublicationContext.Provenance do
  @moduledoc """
  The timeline publication context that quality gate and operational readiness summaries carry:
  publication, dependency impact and timeline diff fields, and the branch-local publication
  pressure flags derived from them. Not a family of its own: `steps/1`, `flags/0` and
  `projection_fields/0` are shared by the two declarations that include it.
  """

  @count_maps ~w(publication_status_counts dependency_impact_status_counts publication_authority_counts)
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
           ["invalidated_downstream_product_ids" | @dependency_lists] ++
           ~w(changed_timeline_ids review_timeline_ids)
  @integers ~w(
    dependency_impact_row_count timeline_diff_row_count timeline_diff_changed_count
    timeline_diff_review_required_count
  )
  @maps ["changed_field_counts", "timeline_ids_by_changed_field" | @count_maps]
  @publication_maps ~w(
    publication_status_counts publication_authority_counts
    timeline_publication_source_artifact_type_counts
  )

  @doc """
  The replay steps copying the context out of the summary. With `type_counts_fallback?`, a missing
  `timeline_publication_source_artifact_type_counts` falls back to `source_artifact_type_counts`.
  """
  def steps(type_counts_fallback?) do
    [
      {:copy,
       Enum.map(@integers, &{&1, :integer}) ++
         Enum.map(@maps, &{&1, :map}) ++ Enum.map(@lists, &{&1, :list})},
      {:fun,
       fn summary, _fields ->
         fallback =
           if type_counts_fallback?,
             do: Map.get(summary, "source_artifact_type_counts", %{}),
             else: %{}

         %{
           "timeline_publication_source_artifact_type_counts" =>
             Map.get(summary, "timeline_publication_source_artifact_type_counts", fallback)
         }
       end}
    ]
  end

  @doc "The branch-local publication pressure flags."
  def flags do
    [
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
         {:positive_at, "publication_status_counts", "published_with_downstream_invalidations"}
       ]},
      {:review,
       [
         {:positive, "timeline_diff_review_required_count"},
         {:nonempty_list, "review_timeline_ids"},
         {:positive_at, "publication_status_counts", "review_required"},
         {:flag, :dependency}
       ]},
      {:publication,
       [{:any_nonempty_map, @publication_maps}, {:any_nonempty_list, @publication_lists}]},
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
  end

  @doc "The projection flags of `flags/0`."
  def projection_flags do
    ~w(
      branch_local_timeline_publication_pressure
      branch_local_timeline_publication_dependency_pressure
      branch_local_timeline_publication_changed_field_pressure
      branch_local_timeline_publication_invalidation_pressure
      branch_local_timeline_publication_review_pressure
    )
  end

  @doc "The fields of the context projected from the source reports of `family` under `prefix`."
  def projected_fields(source_reports, family, prefix) do
    Orbital.Lineage.Project.project(source_reports, family, prefix, [
      {"publication_status_counts", :merge_count_maps},
      {"dependency_impact_status_counts", :merge_count_maps},
      {"publication_authority_counts", :merge_count_maps},
      {"timeline_publication_source_artifact_type_counts", :merge_count_maps},
      {"publication_ids", :merge_string_lists},
      {"source_artifact_ids", :merge_string_lists},
      {"supersedes_artifact_ids", :merge_string_lists},
      {"downstream_product_ids", :merge_string_lists},
      {"invalidated_downstream_product_ids", :merge_string_lists},
      {"downstream_invalidation_reason_counts", :merge_count_maps},
      {"invalidated_downstream_product_ids_by_reason", :merge_string_list_maps},
      {"dependency_impact_row_count", :count},
      {"impacted_dependency_activity_ids", :merge_string_lists},
      {"impacted_dependency_timeline_ids", :merge_string_lists},
      {"impacted_exclusive_with_activity_ids", :merge_string_lists},
      {"impacted_exclusive_with_timeline_ids", :merge_string_lists},
      {"timeline_diff_row_count", :count},
      {"timeline_diff_changed_count", :count},
      {"timeline_diff_review_required_count", :count},
      {"changed_field_counts", :merge_count_maps},
      {"changed_timeline_ids", :merge_string_lists},
      {"review_timeline_ids", :merge_string_lists},
      {"timeline_ids_by_changed_field", :merge_string_list_maps}
    ])
  end
end
