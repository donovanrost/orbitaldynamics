defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.Collect do
  @moduledoc """
  Timeline publication summaries (`timeline_publication_summary.v2`); a review or import row
  carrying the publication is rebuilt into a summary.
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  @handoff_row_types %{
    "operator_review_package" => "timeline_publication_review",
    "scheduler_handoff_manifest" => "review_timeline_publication"
  }
  @handoff_row_type_keys ~w(review_type import_type row_type action import_action)
  @source_row_fields ~w(publication_id publication_sequence publication_status
                        downstream_invalidation_status publication_authority source_artifact_id
                        source_artifact_type supersedes_artifact_ids downstream_product_ids
                        dependency_impact_status)
  @replay_detail_keys ~w(invalidated_downstream_product_ids downstream_invalidation_reason_counts
                         invalidated_downstream_product_ids_by_reason dependency_impact_row_count
                         impacted_source_activity_ids impacted_source_timeline_ids
                         dependent_activity_ids dependent_timeline_ids
                         source_dependent_activity_ids source_dependent_timeline_ids
                         replacement_dependent_activity_ids replacement_dependent_timeline_ids
                         impacted_dependency_activity_ids impacted_dependency_timeline_ids
                         impacted_exclusive_with_activity_ids impacted_exclusive_with_timeline_ids
                         timeline_diff_row_count timeline_diff_changed_count
                         timeline_diff_review_required_count changed_field_counts
                         changed_timeline_ids review_timeline_ids timeline_ids_by_changed_field)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_publication_summary"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        build_order: :direct_first,
        rules: [{:report, [&summary?/1]}],
        review: &review_summary/4
      },
      planner: %{prior_lists: true, keys: keys, self: {"timeline_publication_summary.v2", :as_is}}
    }
  end

  defp summary?(summary) do
    is_binary(summary["publication_id"]) and is_binary(summary["source_artifact_id"]) and
      (summary["model"] == "artifact_only_timeline_publication_summary" or
         summary["schema_contract"] == "timeline_publication_summary.v2")
  end

  # The first handoff row of the container's row type gives the summary.
  defp review_summary(kind, _matcher, path, container) do
    container = Encoding.encode_value(container)
    path = "#{path}.rows.source_timeline_publication_summary"
    row_type = Map.fetch!(@handoff_row_types, kind)

    container
    |> Map.get("rows", [])
    |> List.wrap()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.find_value(fn row ->
      if handoff_row?(row, row_type), do: handoff_summary(path, row, container)
    end)
  end

  defp handoff_row?(%{} = row, row_type),
    do: Enum.any?(@handoff_row_type_keys, &(Map.get(row, &1) == row_type))

  defp handoff_row?(_row, _row_type), do: false

  defp handoff_summary(path, row, container) do
    summary = summary_from_row(row)

    if is_map(summary) and replay_detail_summary?(summary) do
      {path, ResultArtifactTrustBoundary.inherit(summary, container)}
    else
      case Map.get(row, "source_timeline_publication_summary") do
        %{} = embedded -> {path, ResultArtifactTrustBoundary.inherit(embedded, container)}
        _embedded -> nil
      end
    end
  end

  defp summary_from_row(row) do
    source_row =
      case Map.get(row, "source_review_row") do
        %{} = source_review_row -> source_review_row
        _source_review_row -> row
      end

    summary =
      %{
        "schema_contract" => "timeline_publication_summary.v2",
        "model" => "artifact_only_timeline_publication_summary",
        "validation_level" => "artifact_contract",
        "source" => source_row["source_artifact_type"],
        "assumptions" => %{
          "execution_boundary" => "artifact_only_no_schedule_mutation",
          "notification_delivery" => "host_system_owned",
          "publication_authority" => source_row["publication_authority"],
          "operator_authority" => "not_granted_by_summary"
        },
        "model_limits" => OrbitalDynamics.Timeline.model_limits()
      }
      |> Map.merge(Map.take(source_row, @source_row_fields ++ @replay_detail_keys))
      |> Encoding.compact_map()

    if Map.has_key?(summary, "publication_id"), do: summary
  end

  defp replay_detail_summary?(summary),
    do: Enum.any?(@replay_detail_keys, &present_detail?(summary[&1]))

  defp present_detail?(value) when value in [nil, "", []], do: false
  defp present_detail?(%{} = value), do: map_size(value) > 0
  defp present_detail?(value) when is_number(value), do: value != 0
  defp present_detail?(_value), do: true
end
