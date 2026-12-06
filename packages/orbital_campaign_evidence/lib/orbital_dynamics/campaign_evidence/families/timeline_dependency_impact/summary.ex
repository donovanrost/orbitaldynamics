defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.Summary do
  @moduledoc """
  The summary declaration of the `timeline_dependency_impact_summary.v2` summaries of a
  candidate refresh (see `Orbital.Lineage.Summary`). Counts and identifiers come from a
  summary's `dependency_impact_rows` when it has any, and from its own fields otherwise.
  """

  alias Orbital.Lineage.Aggregate

  @numeric_counts ~w(
    source_activity_count replacement_activity_count changed_source_activity_count
    changed_source_timeline_count
  )

  # {summary field, row scope}: rows counted by scope.
  @scope_counts [
    {"source_dependent_activity_count", "source"},
    {"replacement_dependent_activity_count", "replacement"}
  ]

  # {summary field, row field}: rows counted by value.
  @row_value_counts [
    {"dependency_impact_status_counts", "dependency_impact_status"},
    {"dependency_impact_scope_counts", "scope"},
    {"required_operator_action_counts", "required_operator_action"}
  ]

  # {summary field, fields read from each row (or the summary), whether a row counts an
  # identifier once}.
  @id_counts [
    {"impacted_source_activity_id_counts",
     ~w(impacted_source_activity_ids impacted_source_activity_id), false},
    {"impacted_source_timeline_id_counts",
     ~w(impacted_source_timeline_ids impacted_source_timeline_id), false},
    {"impacted_dependency_activity_id_counts",
     ~w(impacted_dependency_activity_ids impacted_dependency_activity_id), false},
    {"impacted_dependency_timeline_id_counts",
     ~w(impacted_dependency_timeline_ids impacted_dependency_timeline_id), false},
    {"impacted_exclusive_activity_id_counts",
     ~w(impacted_exclusive_with_activity_ids impacted_exclusive_activity_ids impacted_exclusive_activity_id),
     false},
    {"impacted_exclusive_timeline_id_counts",
     ~w(impacted_exclusive_with_timeline_ids impacted_exclusive_timeline_ids impacted_exclusive_timeline_id),
     false},
    {"dependent_activity_id_counts",
     ~w(dependent_activity_ids source_dependent_activity_ids replacement_dependent_activity_ids activity_id),
     true},
    {"dependent_timeline_id_counts",
     ~w(dependent_timeline_ids source_dependent_timeline_ids replacement_dependent_timeline_ids timeline_id),
     true}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "timeline_dependency_impact_summary.v2"},
        trust: %{row: [], report: [{:fun, &trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &row_count(&1, "row_count")},
           {"dependent_activity_count", :sum_count, &row_count(&1, "dependent_activity_count")}
         ] ++
           for(field <- @numeric_counts, do: {field, :sum_count, field}) ++
           for(
             {field, scope} <- @scope_counts,
             do: {field, :sum_count, &scope_count(&1, field, scope)}
           ) ++
           for(
             {field, row_field} <- @row_value_counts,
             do: {field, :count_maps, &row_value_counts(&1, field, row_field)}
           ) ++
           for(
             {field, fields, unique?} <- @id_counts,
             do: {field, :count_maps, &id_counts(&1, fields, unique?)}
           )}
      ]
    }
  end

  defp rows(report), do: report |> Map.get("dependency_impact_rows", []) |> Enum.filter(&is_map/1)

  defp row_value(row, "scope"), do: Map.get(row, "scope") || row["dependency_impact_scope"]
  defp row_value(row, field), do: Map.get(row, field)

  defp row_count(report, field) do
    case rows(report) do
      [] -> report[field]
      rows -> length(rows)
    end
  end

  defp scope_count(report, field, scope) do
    case rows(report) do
      [] -> report[field]
      rows -> Enum.count(rows, &(&1 |> row_value("scope") |> Aggregate.token() == scope))
    end
  end

  defp row_value_counts(report, field, row_field) do
    case rows(report) do
      [] -> Map.get(report, field)
      rows -> rows |> Enum.map(&row_value(&1, row_field)) |> Aggregate.token_frequencies()
    end
  end

  # Identifiers from the rows' `fields`, or the summary's when no row has any.
  defp id_counts(report, fields, unique?) do
    row_ids = report |> rows() |> Enum.flat_map(&ids(&1, fields, unique?))

    if(row_ids == [], do: ids(report, fields, unique?), else: row_ids)
    |> Aggregate.token_frequencies()
  end

  defp ids(source, fields, unique?) do
    ids = Enum.flat_map(fields, &(source |> Map.get(&1) |> List.wrap()))
    if unique?, do: Enum.uniq(ids), else: ids
  end

  defp trust_boundaries(%{"dependency_impact_rows" => rows} = report) when is_list(rows) do
    Enum.flat_map(rows, fn row ->
      [
        row["source_trust_boundary"],
        row["trust_boundary"],
        get_in(row, ["source_timeline_dependency_impact", "trust_boundary"]),
        get_in(row, ["source_timeline_dependency_impact", "provenance", "trust_boundary"])
      ]
    end) ++ [report["trust_boundary"], get_in(report, ["provenance", "trust_boundary"])]
  end

  defp trust_boundaries(report) do
    [
      report["trust_boundary"],
      get_in(report, ["provenance", "trust_boundary"]),
      get_in(report, ["metadata", "trust_boundary"])
      | List.wrap(report["trust_boundaries"])
    ]
  end
end
