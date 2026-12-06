defmodule Orbital.Campaign.Contracts.CandidateRefreshLineageFields do
  @moduledoc """
  Field-name lists for the publication-lineage and resource-availability source-report fields
  of `candidate_refresh.v2`, shared by its validator.
  """

  @publication_lineage_id_array_fields [
    "source_report_timeline_publication_ids",
    "source_report_timeline_publication_source_artifact_ids",
    "source_report_timeline_publication_supersedes_artifact_ids",
    "source_report_timeline_publication_downstream_product_ids",
    "source_report_timeline_publication_invalidated_downstream_product_ids",
    "source_report_timeline_publication_impacted_source_activity_ids",
    "source_report_timeline_publication_impacted_source_timeline_ids",
    "source_report_timeline_publication_dependent_activity_ids",
    "source_report_timeline_publication_dependent_timeline_ids",
    "source_report_timeline_publication_source_dependent_activity_ids",
    "source_report_timeline_publication_source_dependent_timeline_ids",
    "source_report_timeline_publication_replacement_dependent_activity_ids",
    "source_report_timeline_publication_replacement_dependent_timeline_ids",
    "source_report_operational_readiness_publication_ids",
    "source_report_operational_readiness_source_artifact_ids",
    "source_report_operational_readiness_supersedes_artifact_ids",
    "source_report_operational_readiness_downstream_product_ids",
    "source_report_operational_readiness_invalidated_downstream_product_ids",
    "source_report_quality_gate_publication_ids",
    "source_report_quality_gate_source_artifact_ids",
    "source_report_quality_gate_supersedes_artifact_ids",
    "source_report_quality_gate_downstream_product_ids",
    "source_report_quality_gate_invalidated_downstream_product_ids"
  ]

  @publication_lineage_count_map_fields [
    "source_report_timeline_publication_downstream_invalidation_reason_counts",
    "source_report_timeline_publication_source_artifact_type_counts",
    "source_report_operational_readiness_timeline_publication_source_artifact_type_counts",
    "source_report_quality_gate_timeline_publication_source_artifact_type_counts"
  ]

  @publication_lineage_stable_id_array_map_fields [
    "source_report_timeline_publication_invalidated_downstream_product_ids_by_reason"
  ]

  def publication_lineage_id_array_fields, do: @publication_lineage_id_array_fields
  def publication_lineage_count_map_fields, do: @publication_lineage_count_map_fields

  def publication_lineage_stable_id_array_map_fields,
    do: @publication_lineage_stable_id_array_map_fields
end
