defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.RiskContext do
  @moduledoc """
  The risk-context declaration of the timeline_publication family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "timeline_publication_",
      match: [
        %{"type" => "timeline_publication_pressure"},
        %{"feedback_scope" => "timeline_publication"}
      ],
      fields: [
        {"ids", "publication_id"},
        {"sequences", "publication_sequence"},
        {"statuses", "publication_status"},
        {"downstream_invalidation_statuses", "downstream_invalidation_status"},
        {"dependency_impact_statuses", "dependency_impact_status"},
        {"source_artifact_ids", "source_artifact_id"},
        {"source_artifact_types", "source_artifact_type"},
        {"authorities", "publication_authority"},
        {"supersedes_artifact_ids", ["supersedes_artifact_ids"]},
        {"downstream_product_ids", ["downstream_product_ids"]},
        {"invalidated_downstream_product_ids", ["invalidated_downstream_product_ids"]},
        {"downstream_invalidation_reason_count_maps", "downstream_invalidation_reason_counts"},
        {"downstream_invalidation_reasons", ["downstream_invalidation_reasons"]},
        {"invalidated_downstream_product_ids_by_reason",
         "invalidated_downstream_product_ids_by_reason"},
        {"dependency_impact_row_count_values", "dependency_impact_row_count"},
        {"timeline_diff_row_count_values", "timeline_diff_row_count"},
        {"timeline_diff_changed_count_values", "timeline_diff_changed_count"},
        {"timeline_diff_review_required_count_values", "timeline_diff_review_required_count"},
        {"changed_field_count_maps", "changed_field_counts"},
        {"changed_fields", ["changed_fields"]},
        {"changed_timeline_ids", ["changed_timeline_ids"]},
        {"review_timeline_ids", ["review_timeline_ids"]},
        {"timeline_ids_by_changed_field", "timeline_ids_by_changed_field"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]},
        {"assumption_maps", "assumptions"}
      ]
    }
  end
end
