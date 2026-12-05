defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.Risk do
  @moduledoc """
  The risk of a timeline_publication provenance summary: timeline publication pressure.
  """

  @copied ~w(
    changed_field_counts dependency_impact_row_count dependency_impact_status_counts
    dependent_activity_ids dependent_timeline_ids downstream_invalidation_reason_counts
    downstream_invalidation_status_counts downstream_product_ids
    impacted_source_activity_ids impacted_source_timeline_ids
    invalidated_downstream_product_ids publication_ids publication_status_counts
    review_timeline_ids source_artifact_ids supersedes_artifact_ids trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_timeline_publication_pressure"}]],
      suppressed_by: {:ref, :timeline_publication},
      rows: [
        %{
          name: :timeline_publication,
          copy: @copied,
          keys: %{
            "changed_fields" => "changed_field_counts",
            "downstream_invalidation_reasons" => "downstream_invalidation_reason_counts"
          },
          fields: %{
            "changed_timeline_ids" => {:fun, &changed_timeline_ids/1},
            "feedback_scope" => {:const, "timeline_publication"},
            "feedback_source" => {:const, "candidate_source.timeline_publication_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline publication replay reports downstream invalidation, dependency, changed-field, or review pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_publication_pressure"}
          }
        }
      ]
    }
  end

  # The report's changed timelines, else those it lists under each changed field.
  defp changed_timeline_ids(summary) do
    case Map.get(summary, "changed_timeline_ids") do
      [_ | _] = ids ->
        ids

      _other ->
        summary
        |> Map.get("timeline_ids_by_changed_field", %{})
        |> Map.values()
        |> List.flatten()
        |> Enum.uniq()
        |> Enum.sort()
    end
  end
end
