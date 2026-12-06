defmodule OrbitalDynamics.CampaignEvidence.Families.BranchRows do
  @moduledoc """
  Pieces the branches stages of the families share: the trust boundary expression of a pressure
  row, the sorted source lists of an event, and the rows of the suppressed-candidate reports.
  """

  alias Orbital.Artifact.Encoding

  @doc """
  The `Orbital.Lineage.Rows` expression of a row's trust boundary: its own, the one of its
  provenance, each of the `paths` (a list of key paths) and the trust boundary the collected
  report passed down (`_source_report_trust_boundary`).
  """
  def trust_boundary(paths \\ []) do
    {:first,
     ["trust_boundary", {:path, ["provenance", "trust_boundary"]}] ++
       Enum.map(paths, &{:path, &1}) ++ ["_source_report_trust_boundary"]}
  end

  @doc "The trust boundary a report, summary or row carries itself."
  def report_trust_boundary(report),
    do: Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

  @doc "The distinct non-empty encoded values, sorted."
  def sorted_values(values) do
    values
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc """
  The source list of a field in a row, its throughput model and its activity context, `[]`
  without one.
  """
  def nested_sources(row, field) do
    sorted_values([
      row[field <> "_source"],
      row[field <> "_sources"],
      get_in(row, ["throughput_model", field <> "_source"]),
      get_in(row, ["throughput_model", field <> "_sources"]),
      get_in(row, ["activity_context", field <> "_source"]),
      get_in(row, ["activity_context", field <> "_sources"])
    ])
  end

  @doc """
  The branches of `{source_path, report}` entries whose reports list suppressed candidates:
  every candidate row is marked with the report's trust boundary (and the `extra` fields of the
  report) and given to `build.(row, source_path)`.
  """
  def suppressed_candidates(entries, build, extra \\ fn _report -> %{} end) do
    Enum.flat_map(entries, fn {source_path, report} ->
      marks =
        Map.put(extra.(report), "_source_report_trust_boundary", report_trust_boundary(report))

      report
      |> Map.get("suppressed_candidates", [])
      |> Enum.map(&Encoding.encode_value/1)
      |> Enum.flat_map(&build.(Map.merge(&1, marks), source_path))
    end)
  end
end
