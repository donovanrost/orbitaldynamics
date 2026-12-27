defmodule Orbital.Campaign.IdentityScopes do
  @moduledoc """
  Generated-identifier scopes published in the schema identity policy.

  Each scope names one artifact path whose identifiers are generated, with the fields that
  determine the identity and the ordering invariants. The scope for a contract that declares
  its own (`accepted_planning_state.v1`) comes from that contract; the rest are still
  listed here until their contracts declare them.
  """

  alias Orbital.OrbitData.AcceptedStateContract

  @doc "All generated-identifier scopes, in published order."
  @spec all() :: [map()]
  def all do
    scopes_before() ++ AcceptedStateContract.generated_id_scopes() ++ scopes_after()
  end

  defp scopes_before do
    [
      %{
        "scope" => "candidate_refresh.v2.candidate_activities",
        "identity_fields" => [
          "scenario_id",
          "type",
          "source_window_id",
          "target_id",
          "ground_station_id"
        ],
        "ordering" => ["result_event_type", "scenario_id", "source_window_id", "starts_at_s"]
      },
      %{
        "scope" => "candidate_refresh.v2.refreshed_windows.generated_window_id",
        "generated_id_field" => "id",
        "identity_fields" => [
          "type",
          "scenario_id",
          "target_id",
          "ground_station_id",
          "starts_at_s",
          "ends_at_s"
        ],
        "ordering" => [
          "type",
          "scenario_id",
          "target_id",
          "ground_station_id",
          "starts_at_s",
          "id"
        ],
        "semantic_invariants" => [
          "source_record_order_must_not_change_generated_window_id",
          "canonical_source_event_sort_key_must_drive_window_index",
          "same_semantic_source_window_must_keep_generated_window_id"
        ]
      }
    ]
  end

  defp scopes_after do
    [
      %{
        "scope" => "contact_contention_report.v2.conflict_groups.generated_group_id",
        "generated_id_field" => "id",
        "identity_fields" => [
          "resource_scope",
          "ground_station_id",
          "spacecraft_id",
          "starts_at_s",
          "ends_at_s",
          "contact_ids"
        ],
        "ordering" => [
          "resource_scope",
          "ground_station_id",
          "spacecraft_id",
          "starts_at_s",
          "id"
        ],
        "semantic_invariants" => [
          "source_record_order_must_not_change_generated_group_id",
          "canonical_contact_sort_key_must_drive_conflict_group_index",
          "same_semantic_contention_group_must_keep_generated_group_id"
        ]
      },
      %{
        "scope" => "contact_contention_resolution_report.v2.recommendations.generated_group_id",
        "generated_id_field" => "group_id",
        "identity_fields" => [
          "group_id",
          "resource_scope",
          "ground_station_id",
          "spacecraft_id",
          "starts_at_s",
          "selected_contact_id",
          "deferred_contact_ids"
        ],
        "ordering" => [
          "resource_scope",
          "ground_station_id",
          "spacecraft_id",
          "starts_at_s",
          "group_id"
        ],
        "semantic_invariants" => [
          "contention_group_id_must_flow_to_recommendation_group_id",
          "source_record_order_must_not_change_recommendation_group_id",
          "resolution_ordering_must_not_change_group_identity"
        ]
      },
      %{
        "scope" => "relay_data_path_summary.v1.rows.generated_route_id",
        "identity_fields" => [
          "source_spacecraft_id",
          "relay_chain_spacecraft_ids",
          "ground_station_id",
          "ground_downlink_contact_id",
          "release_s",
          "bits",
          "delivery_status",
          "hop_contact_ids",
          "latency_s",
          "latency_limit_s",
          "product_ids",
          "collection_ids"
        ],
        "explicit_id_fields" => ["route_id", "id", "data_path_id"],
        "ordering" => [
          "source_spacecraft_id",
          "ground_downlink_contact_id",
          "semantic_route_fingerprint"
        ],
        "semantic_invariants" => [
          "source_record_order_must_not_change_generated_route_id",
          "semantic_route_evidence_changes_must_change_generated_route_id",
          "explicit_route_id_takes_precedence_over_generated_route_id"
        ]
      },
      %{
        "scope" => "timeline_publication_summary.v2.publication_id",
        "generated_id_field" => "publication_id",
        "identity_fields" => [
          "publication_sequence",
          "source_artifact_id",
          "supersedes_artifact_ids"
        ],
        "ordering" => [
          "publication_sequence",
          "source_artifact_id",
          "supersedes_artifact_ids"
        ],
        "semantic_invariants" => [
          "source_record_order_must_not_change_publication_id",
          "same_publication_sequence_and_artifact_lineage_must_keep_publication_id",
          "publication_id_serializes_declared_artifact_lineage"
        ]
      }
    ]
  end
end
