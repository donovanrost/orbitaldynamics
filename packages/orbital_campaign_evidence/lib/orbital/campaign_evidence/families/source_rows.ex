defmodule Orbital.CampaignEvidence.Families.SourceRows do
  @moduledoc """
  Readers the summaries of row-based reports (constraint, objective satisfaction, objective
  tradeoff, score term) share.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceObjectives.ObjectiveSatisfaction

  @doc """
  The trust boundaries of `rows`, each row defaulting to the boundary its `report` declares
  (as `_source_report_trust_boundary`) before `trust_boundary_fun` reads it.
  """
  @spec trust_boundaries([map()], map(), (map() -> term())) :: [term()]
  def trust_boundaries(rows, report, trust_boundary_fun) do
    boundary =
      report["trust_boundary"] || get_in(report, ["provenance", "trust_boundary"]) ||
        get_in(report, ["metadata", "trust_boundary"]) ||
        get_in(report, ["assumptions", "trust_boundary"])

    Enum.map(rows, fn row ->
      row
      |> Encoding.encode_value()
      |> Map.put_new("_source_report_trust_boundary", boundary)
      |> trust_boundary_fun.()
    end)
  end

  @doc """
  Summary fields counting the ground stations, targets, collections and source activities the
  rows of a report name; `rows` reads a report's rows.
  """
  @spec identity_fields((map() -> [map()]), (map() -> term()), (map() -> [term()] | nil)) ::
          [{String.t(), :count_maps, (map() -> map() | nil)}]
  def identity_fields(rows, station_id, source_activity_ids) do
    [
      {"ground_station_counts", &Enum.map(&1, station_id)},
      {"target_counts", &Enum.flat_map(&1, fn row -> ObjectiveSatisfaction.target_ids(row) end)},
      {"collection_counts",
       &Enum.flat_map(&1, fn row ->
         ObjectiveSatisfaction.identity_values(row, "collection_id") || []
       end)},
      {"source_activity_id_counts",
       &Enum.flat_map(&1, fn row -> source_activity_ids.(row) || [] end)}
    ]
    |> Enum.map(fn {field, values} ->
      {field, :count_maps, &(&1 |> rows.() |> values.() |> Aggregate.token_frequencies())}
    end)
  end
end
