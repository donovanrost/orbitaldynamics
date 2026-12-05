defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.Summary do
  @moduledoc """
  The summary declaration of the `timeline_publication_summary.v1` summaries of a candidate
  refresh (see `Orbital.Lineage.Summary`).
  """

  # {summary field, publication summary field}: values counted by token.
  @value_counts [
    {"source_summary_model_counts", "model"},
    {"source_summary_schema_contract_counts", "schema_contract"},
    {"publication_status_counts", "publication_status"},
    {"downstream_invalidation_status_counts", "downstream_invalidation_status"},
    {"dependency_impact_status_counts", "dependency_impact_status"},
    {"publication_authority_counts", "publication_authority"},
    {"source_artifact_type_counts", "source_artifact_type"}
  ]

  @id_lists ~w(
    supersedes_artifact_ids downstream_product_ids invalidated_downstream_product_ids
    impacted_source_activity_ids impacted_source_timeline_ids dependent_activity_ids
    dependent_timeline_ids source_dependent_activity_ids source_dependent_timeline_ids
    replacement_dependent_activity_ids replacement_dependent_timeline_ids
    impacted_dependency_activity_ids impacted_dependency_timeline_ids
    impacted_exclusive_with_activity_ids impacted_exclusive_with_timeline_ids
    changed_timeline_ids review_timeline_ids
  )

  @counts ~w(
    dependency_impact_row_count timeline_diff_row_count timeline_diff_changed_count
    timeline_diff_review_required_count
  )

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "timeline_publication_summary.v1"},
        trust: :report,
        counts: false
      },
      steps: [
        {:put, "row_count", &length/1},
        {:fields,
         for({field, source} <- @value_counts, do: {field, :count_maps, {:token, source}}) ++
           [
             {"publication_ids", {:or_empty, :strings}, &List.wrap(&1["publication_id"])},
             {"source_artifact_ids", {:or_empty, :strings}, &List.wrap(&1["source_artifact_id"])}
           ] ++
           for(field <- @counts, do: {field, :sum_count, field}) ++
           for(field <- @id_lists, do: {field, {:or_empty, :strings}, &Map.get(&1, field, [])}) ++
           [
             {"downstream_invalidation_reason_counts", :count_maps,
              "downstream_invalidation_reason_counts"},
             {"invalidated_downstream_product_ids_by_reason", :string_lists,
              "invalidated_downstream_product_ids_by_reason"},
             {"changed_field_counts", :count_maps, "changed_field_counts"},
             {"timeline_ids_by_changed_field", :string_lists, "timeline_ids_by_changed_field"}
           ]}
      ]
    }
  end
end
