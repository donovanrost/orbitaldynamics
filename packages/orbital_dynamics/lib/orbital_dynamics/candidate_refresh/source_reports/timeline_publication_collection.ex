defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelinePublicationCollection do
  @moduledoc false

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @summary_keys [
    "source_timeline_publication_summary",
    "timeline_publication_summary"
  ]

  # The handoff row type each review kind looks for.
  @handoff_row_types %{
    "operator_review_package" => "timeline_publication_review",
    "cadence_import_manifest" => "review_timeline_publication"
  }

  # Row keys that may carry the handoff row type, in match order.
  @handoff_row_type_keys ["review_type", "import_type", "row_type", "action", "import_action"]

  @source_row_fields [
    "publication_id",
    "publication_sequence",
    "publication_status",
    "downstream_invalidation_status",
    "publication_authority",
    "source_artifact_id",
    "source_artifact_type",
    "supersedes_artifact_ids",
    "downstream_product_ids",
    "dependency_impact_status"
  ]

  @replay_detail_keys [
    "invalidated_downstream_product_ids",
    "downstream_invalidation_reason_counts",
    "invalidated_downstream_product_ids_by_reason",
    "dependency_impact_row_count",
    "impacted_source_activity_ids",
    "impacted_source_timeline_ids",
    "dependent_activity_ids",
    "dependent_timeline_ids",
    "source_dependent_activity_ids",
    "source_dependent_timeline_ids",
    "replacement_dependent_activity_ids",
    "replacement_dependent_timeline_ids",
    "impacted_dependency_activity_ids",
    "impacted_dependency_timeline_ids",
    "impacted_exclusive_with_activity_ids",
    "impacted_exclusive_with_timeline_ids",
    "timeline_diff_row_count",
    "timeline_diff_changed_count",
    "timeline_diff_review_required_count",
    "changed_field_counts",
    "changed_timeline_ids",
    "review_timeline_ids",
    "timeline_ids_by_changed_field"
  ]

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> TimelineCollection.direct_entries(@summary_keys, &entries/2)
    |> Kernel.++(
      refresh
      |> source_result_artifacts_fun.()
      |> Enum.flat_map(fn {path, artifact} ->
        TimelineCollection.nested_entries(
          path,
          TimelineCollection.stringify_keys(artifact),
          @summary_keys,
          &entries/2,
          inherit_result_artifact_trust_boundary_fun
        )
      end)
    )
    |> Kernel.++(
      TimelineCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        &TimelineCollection.stringify_keys/1,
        &review_entries/3
      )
    )
    |> TimelineCollection.accepted_reports(&summary?/1, &TimelineCollection.stringify_keys/1)
  end

  defp entries(path, value) do
    TimelineCollection.entries(path, value, &stringify_keys/1, &summary?/1)
  end

  defp summary?(%{} = summary) do
    model = Map.get(summary, "model") || Map.get(summary, :model)
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)

    publication_id = Map.get(summary, "publication_id") || Map.get(summary, :publication_id)

    source_artifact_id =
      Map.get(summary, "source_artifact_id") || Map.get(summary, :source_artifact_id)

    is_binary(publication_id) and is_binary(source_artifact_id) and
      (model == "artifact_only_timeline_publication_summary" or
         schema_contract == "timeline_publication_summary.v1")
  end

  defp summary?(_summary), do: false

  ## Operator review packages and cadence import manifests

  # The first handoff row yields the summary: rebuilt from the row when it
  # carries replay details, otherwise the summary embedded in the row.
  defp review_entries(path, value, kind) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      review_summary(entry_path, stringify_keys(entry_value), kind)
    end)
  end

  defp review_summary(path, %{} = artifact, kind) do
    path = "#{path}.rows.source_timeline_publication_summary"
    row_type = Map.fetch!(@handoff_row_types, kind)

    artifact
    |> Map.get("rows", [])
    |> List.wrap()
    |> Enum.map(&stringify_keys/1)
    |> Enum.find_value(fn row ->
      if handoff_row?(row, row_type) do
        case summary_from_handoff_row(row) do
          %{} = summary ->
            if replay_detail_summary?(summary) do
              {path, TimelineCollection.inherit_trust_boundary(summary, artifact)}
            else
              embedded_handoff_summary(path, row, artifact)
            end

          _summary ->
            embedded_handoff_summary(path, row, artifact)
        end
      end
    end)
  end

  defp embedded_handoff_summary(path, row, artifact) do
    case Map.get(row, "source_timeline_publication_summary") do
      %{} = summary -> {path, TimelineCollection.inherit_trust_boundary(summary, artifact)}
      _summary -> nil
    end
  end

  defp handoff_row?(%{} = row, row_type) do
    Enum.any?(@handoff_row_type_keys, fn key -> match?(%{^key => ^row_type}, row) end)
  end

  defp handoff_row?(_row, _row_type), do: false

  defp summary_from_handoff_row(%{} = row) do
    source_row =
      case Map.get(row, "source_review_row") do
        %{} = source_review_row -> source_review_row
        _source_review_row -> row
      end
      |> stringify_keys()

    source_row
    |> summary_from_source_row()
    |> compact_map()
    |> case do
      %{"publication_id" => _publication_id} = summary -> summary
      _summary -> nil
    end
  end

  defp summary_from_source_row(%{} = source_row) do
    %{
      "schema_contract" => "timeline_publication_summary.v1",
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
  end

  defp replay_detail_summary?(%{} = summary) do
    Enum.any?(@replay_detail_keys, fn key -> present_replay_detail?(summary[key]) end)
  end

  defp present_replay_detail?(nil), do: false
  defp present_replay_detail?(""), do: false
  defp present_replay_detail?([]), do: false
  defp present_replay_detail?(%{} = value), do: map_size(value) > 0
  defp present_replay_detail?(value) when is_number(value), do: value != 0
  defp present_replay_detail?(_value), do: true

  defp stringify_keys(value), do: TimelineCollection.stringify_keys_preserving_lists(value)
end
