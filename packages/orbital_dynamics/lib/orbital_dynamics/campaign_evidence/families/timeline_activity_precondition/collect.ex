defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.Collect do
  @moduledoc """
  Timeline activity precondition summaries (`timeline_activity_precondition_summary.v1`); the
  review rows of a package or manifest are rebuilt into one summary.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Collect, as: Engine
  alias Orbital.Lineage.Profile
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common

  @contract "timeline_activity_precondition_summary.v1"
  @model "artifact_only_timeline_activity_precondition_summary"
  @review %{type: "timeline_activity_precondition_review", action: "review_timeline_precondition"}
  @row_paths %{
    "operator_review_package" => "rows.source_timeline_activity_precondition_summary",
    "scheduler_handoff_manifest" =>
      "rows.source_review_row.source_timeline_activity_precondition_summary"
  }
  @row_defaults ~w(activity_id timeline_id activity_type precondition_status
                   blocked_precondition_count review_precondition_count blocked_precondition_types
                   review_precondition_types dependency_activity_ids dependency_timeline_ids
                   exclusive_with_activity_ids exclusive_with_timeline_ids
                   duplicate_dependency_activity_ids duplicate_dependency_timeline_ids
                   duplicate_exclusivity_activity_ids duplicate_exclusivity_timeline_ids
                   allow_overlap invalid_activity_input invalid_activity_input_reason
                   invalid_activity_input_reasons)
  @status_fields %{
    "blocked" => {"blocked_precondition_count", "blocked_precondition_types"},
    "review_required" => {"review_precondition_count", "review_precondition_types"}
  }
  @list_fields ~w(dependency_activity_ids dependency_timeline_ids exclusive_with_activity_ids
                  exclusive_with_timeline_ids duplicate_dependency_activity_ids
                  duplicate_dependency_timeline_ids duplicate_exclusivity_activity_ids
                  duplicate_exclusivity_timeline_ids)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_activity_precondition_summary"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        build_order: :direct_first,
        rules: [{:report, [&summary?/1]}],
        review: &review_summary/4
      },
      planner: %{prior_lists: true, keys: keys, self: {@contract, :inherit}}
    }
  end

  defp summary?(summary) do
    is_list(summary["preconditions"]) and
      (summary["model"] == @model or summary["schema_contract"] in [nil, @contract])
  end

  defp review_summary(kind, matcher, path, container) do
    container = Encoding.encode_value(container)
    row_path = Map.fetch!(@row_paths, kind)

    rows =
      container
      |> Engine.matching_rows(matcher, @review)
      |> Enum.map(&row_summary/1)
      |> Enum.reject(&is_nil/1)

    if rows != [], do: {"#{path}.#{row_path}", summary("#{kind}.#{row_path}", rows, container)}
  end

  defp row_summary(row) do
    embedded =
      Enum.find_value(
        [
          row["source_timeline_activity_precondition_summary"],
          get_in(row, ["source_review_row", "source_timeline_activity_precondition_summary"])
        ],
        %{},
        &if(is_map(&1), do: Encoding.encode_value(&1))
      )

    summary =
      row
      |> Map.drop(["source_review_row", "source_timeline_activity_precondition_summary"])
      |> Map.merge(embedded)
      |> Map.put_new("schema_contract", @contract)
      |> Map.put_new("model", @model)
      |> then(fn merged -> Enum.reduce(@row_defaults, merged, &Map.put_new(&2, &1, row[&1])) end)
      |> Map.put_new("preconditions", Map.get(embedded, "preconditions", []))
      |> Encoding.compact_map()

    if summary?(summary), do: summary
  end

  defp summary(source, rows, container) do
    preconditions =
      rows |> Enum.flat_map(&(Map.get(&1, "preconditions") || [])) |> Enum.filter(&is_map/1)

    %{
      "schema_contract" => @contract,
      "model" => @model,
      "source" => source,
      "source_artifact_type" => Map.get(container, "source_artifact_type"),
      "source_artifact_id" => Map.get(container, "source_artifact_id"),
      "precondition_status" => status(rows, preconditions),
      "blocked_precondition_count" => count(rows, preconditions, "blocked"),
      "review_precondition_count" => count(rows, preconditions, "review_required"),
      "blocked_precondition_types" => types(rows, preconditions, "blocked"),
      "review_precondition_types" => types(rows, preconditions, "review_required"),
      "preconditions" => preconditions,
      "activity_id" => unique_value(rows, "activity_id"),
      "timeline_id" => unique_value(rows, "timeline_id"),
      "allow_overlap" => if(Enum.any?(rows, &(&1["allow_overlap"] == true)), do: true),
      "invalid_activity_input" => Enum.any?(rows, &(&1["invalid_activity_input"] == true)),
      "invalid_activity_input_count" => Enum.count(rows, &(&1["invalid_activity_input"] == true)),
      "invalid_activity_input_reasons" => invalid_reasons(rows),
      "provenance" => Map.get(container, "provenance"),
      "trust_boundary" => Profile.trust_boundary(container)
    }
    |> Map.merge(Map.new(@list_fields, &{&1, sorted_values(rows, &1)}))
    |> Encoding.compact_map()
  end

  defp status(rows, []) do
    cond do
      Enum.any?(rows, &(&1["precondition_status"] == "blocked")) -> "blocked"
      Enum.any?(rows, &(&1["precondition_status"] == "review_required")) -> "review_required"
      Enum.any?(rows, &(&1["invalid_activity_input"] == true)) -> "review_required"
      true -> "clear"
    end
  end

  defp status(_rows, preconditions) do
    cond do
      Enum.any?(preconditions, &(&1["status"] == "blocked")) -> "blocked"
      Enum.any?(preconditions, &(&1["status"] == "review_required")) -> "review_required"
      true -> "clear"
    end
  end

  defp count(rows, [], status) do
    {count_field, _types_field} = Map.fetch!(@status_fields, status)
    Common.sum_report_count(rows, &Common.numeric_report_count(&1, count_field))
  end

  defp count(_rows, preconditions, status),
    do: Enum.count(preconditions, &(&1["status"] == status))

  defp types(rows, [], status) do
    {_count_field, types_field} = Map.fetch!(@status_fields, status)
    rows |> Enum.flat_map(&Map.get(&1, types_field, [])) |> Common.sorted_string_values()
  end

  defp types(_rows, preconditions, status) do
    preconditions
    |> Enum.filter(&(&1["status"] == status))
    |> Enum.map(&Map.get(&1, "type"))
    |> Common.sorted_string_values()
  end

  defp unique_value(rows, field) do
    case rows |> Enum.map(&Map.get(&1, field)) |> Common.sorted_string_values() do
      [value] -> value
      _values -> nil
    end
  end

  defp sorted_values(rows, field),
    do: rows |> Enum.flat_map(&Map.get(&1, field, [])) |> Common.sorted_string_values()

  defp invalid_reasons(rows) do
    rows
    |> Enum.flat_map(fn summary ->
      List.wrap(Map.get(summary, "invalid_activity_input_reasons")) ++
        List.wrap(Map.get(summary, "invalid_activity_input_reason"))
    end)
    |> Common.sorted_string_values()
  end
end
