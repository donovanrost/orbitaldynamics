defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.Collect do
  @moduledoc """
  Timeline dependency impact summaries (`timeline_dependency_impact_summary.v2`); the review
  rows of a package or manifest are rebuilt into one summary.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate
  alias Orbital.Lineage.Collect, as: Engine
  alias Orbital.Lineage.Profile
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common

  @contract "timeline_dependency_impact_summary.v2"
  @review %{
    type: "timeline_dependency_impact_review",
    action: "review_timeline_dependency_impact"
  }
  @row_paths %{
    "operator_review_package" => "rows.source_timeline_dependency_impact",
    "scheduler_handoff_manifest" => "rows.source_review_row.source_timeline_dependency_impact"
  }
  @row_defaults ~w(dependency_impact_status required_operator_action activity_id timeline_id
                   activity_type)
  @impacted ~w(impacted_source_activity_ids impacted_source_timeline_ids
               impacted_dependency_activity_ids impacted_dependency_timeline_ids
               impacted_exclusive_with_activity_ids impacted_exclusive_with_timeline_ids)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_dependency_impact_summary"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        build_order: :direct_first,
        rules: [
          {:report,
           [
             {:all,
              [
                {:list, ["dependency_impact_rows"]},
                [
                  {:field_in, "model", ["artifact_only_timeline_dependency_impact_summary"]},
                  {:contract, [nil, @contract]}
                ]
              ]}
           ]}
        ],
        review: &review_summary/4
      },
      planner: %{prior_lists: true, keys: keys, self: {@contract, :as_is}}
    }
  end

  defp review_summary(kind, matcher, path, container) do
    container = Encoding.encode_value(container)
    row_path = Map.fetch!(@row_paths, kind)

    rows =
      container
      |> Engine.matching_rows(matcher, @review)
      |> Enum.map(&row/1)
      |> Enum.reject(&is_nil/1)

    if rows != [], do: {"#{path}.#{row_path}", summary("#{kind}.#{row_path}", rows, container)}
  end

  defp summary(source, rows, container) do
    %{
      "model" => "artifact_only_timeline_dependency_impact_summary",
      "source" => source,
      "source_artifact_type" => Map.get(container, "source_artifact_type"),
      "source_artifact_id" => Map.get(container, "source_artifact_id"),
      "dependency_impact_rows" => rows,
      "dependent_activity_count" => length(rows),
      "source_dependent_activity_count" => Enum.count(rows, &(row_scope(&1) == "source")),
      "replacement_dependent_activity_count" =>
        Enum.count(rows, &(row_scope(&1) == "replacement")),
      "dependency_impact_status" =>
        if(Enum.any?(rows, &(&1["dependency_impact_status"] == "review_required")),
          do: "review_required",
          else: "clear"
        ),
      "trust_boundary" => Profile.trust_boundary(container)
    }
    |> Map.merge(Map.new(@impacted, &{&1, values(rows, &1)}))
    |> Encoding.maybe_put("provenance", Map.get(container, "provenance"))
    |> Encoding.compact_map()
  end

  defp values(rows, field) do
    rows
    |> Enum.flat_map(fn row ->
      case Map.get(row, field) do
        values when is_list(values) -> values
        value when value in [nil, ""] -> []
        value -> [value]
      end
    end)
    |> Common.sorted_string_values()
  end

  defp row(row) do
    embedded =
      Enum.find_value(
        [
          row["source_timeline_dependency_impact"],
          get_in(row, ["source_review_row", "source_timeline_dependency_impact"])
        ],
        %{},
        &if(is_map(&1), do: Encoding.encode_value(&1))
      )

    impact_row =
      row
      |> Map.drop(["source_review_row", "source_timeline_dependency_impact"])
      |> Map.merge(embedded)
      |> Map.put_new("scope", row["dependency_impact_scope"])
      |> then(fn merged -> Enum.reduce(@row_defaults, merged, &Map.put_new(&2, &1, row[&1])) end)
      |> Encoding.compact_map()

    if row_scope(impact_row) in ["source", "replacement"] or
         impact_row["dependency_impact_status"] not in [nil, ""],
       do: impact_row
  end

  defp row_scope(row),
    do: Aggregate.token(row["dependency_impact_scope"] || Map.get(row, "scope"))
end
